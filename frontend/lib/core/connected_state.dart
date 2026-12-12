import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'state.dart';
import 'peer_phone.dart';

typedef Json = Map<String, dynamic>;
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
DateTime get monday => DateTime.utc(
  istNow.year,
  istNow.month,
  istNow.day,
).subtract(Duration(days: istNow.weekday - 1));
String istTimestamp(DateTime d) {
  final utc = d.toUtc();
  // Workouts are measured in whole seconds. Dropping subsecond precision also
  // avoids tiny host/device clock differences turning a just-started set into
  // a future timestamp at the API boundary.
  final second = DateTime.utc(
    utc.year,
    utc.month,
    utc.day,
    utc.hour,
    utc.minute,
    utc.second,
  );
  return '${second.add(const Duration(hours: 5, minutes: 30)).toIso8601String().replaceAll('Z', '')}+05:30';
}

String istDisplay(dynamic value) {
  final d = DateTime.tryParse(value?.toString() ?? '');
  return d == null
      ? '—'
      : stamp(d.toUtc().add(const Duration(hours: 5, minutes: 30)));
}

String titleCase(String v) => v.isEmpty
    ? v
    : '${v[0].toUpperCase()}${v.substring(1).replaceAll('_', ' ')}';
Json object(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : {};
List<Json> objects(dynamic value) =>
    value is List ? value.map(object).toList() : [];

class ConnectedState extends HealthState {
  ConnectedState({
    LocalStore? store,
    HealthApi? api,
    this.extendedFeatures = false,
  }) : store = store ?? DeviceStore(),
       api = api ?? HealthApi(DeviceConfig.defaults()) {
    _credentialSubscription = this.store.credentialChanges.listen(
      _credentialChanged,
    );
  }
  late final StreamSubscription<String> _credentialSubscription;
  bool _externalSessionChangePending = false;
  void _credentialChanged(String key) {
    if (_disposed ||
        _externalSessionChangePending ||
        !(key == '*' || key == authKey || key.startsWith('$authKey.'))) {
      return;
    }
    _externalSessionChangePending = true;
    unawaited(_invalidateExternalSession());
  }

  Future<void> _invalidateExternalSession() async {
    try {
      // A peer tab may have signed in as a new account. Never erase its token.
      await _localLogout(forgetCredential: false);
      error = 'Your session changed in another tab. Please log in again.';
      notifyListeners();
    } finally {
      _externalSessionChangePending = false;
    }
  }

  static const deferredRoutes = {
    'peers',
    'invite',
    'sharing',
    'peer-progress',
    'admin-jobs',
    'admin-reports',
  };
  @override
  final bool extendedFeatures;
  final LocalStore store;
  HealthApi api;
  bool busy = false, loading = true, offline = false;
  bool _disposed = false;
  int generation = 0;
  Future<void> _cacheWrites = Future<void>.value();
  String? error, principalId;
  Json profile = {},
      today = {},
      aggregate = {},
      peerStats = {},
      selectedSnapshot = {};
  List<Json> habitRows = [],
      catalog = [],
      trackedRows = [],
      workoutRows = [],
      reminderRows = [],
      summaryRows = [],
      connectionRows = [],
      adminRows = [],
      jobRows = [],
      reportRows = [];
  Json? selectedRow, invite, foundUser;
  DateTime weekStart = monday;
  String? draftId, draftFinished;
  int draftVersion = 0;
  Json? draftPayload;
  final Map<String, Json> draftExercises = {};
  String? _summaryRequestId, _summaryRequestWeek;
  final Map<String, String> _generationRequests = {};
  final Map<String, String> _resetRequests = {};
  String get serverKey =>
      sha256.convert(utf8.encode(api.config.baseUrl)).toString();
  String get authKey => 'fittribe.auth.$serverKey.${admin ? 'admin' : 'user'}';
  String get cacheKey =>
      'fittribe.cache.$serverKey.${admin ? 'admin' : 'user'}.$principalId';
  DeviceConfig get config => api.config;
  bool get canSwitchEndpoint => !busy && !loading && draftSets.isEmpty;
  String get weekLabel =>
      '${dateKey(weekStart)} – ${dateKey(weekStart.add(const Duration(days: 6)))} · IST';
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_credentialSubscription.cancel());
    generation++;
    api.client.close();
    super.dispose();
  }

  bool current(int g) => !_disposed && generation == g;
  @override
  void enterPreview({bool asAdmin = false}) {}
  @override
  void go(String next) {
    if (!extendedFeatures && deferredRoutes.contains(next)) return;
    if (next == 'peer-progress' || next == 'sharing') {
      if (!signedIn) return;
      route = next;
      notifyListeners();
      return;
    }
    super.go(next);
    if (next == 'peers' && signedIn && !admin && !busy) {
      unawaited(run(refreshPeers, reload: false));
    }
  }

  Future<void> initialize({bool adminEntry = false}) async {
    final g = ++generation;
    String? restoredPrincipal;
    admin = adminEntry;
    route = admin ? 'admin-login' : 'login';
    loading = true;
    try {
      final raw = await store.read('fittribe.config', secret: false);
      if (!current(g)) return;
      if (raw != null) {
        api = HealthApi(DeviceConfig.fromJson(object(jsonDecode(raw))));
      }
      final requestApi = api;
      {
        final session = await store.readCredential(authKey);
        if (!current(g)) return;
        if (session == null) return;
        final storedPrincipal =
            object(jsonDecode(session))['principal'] as String?;
        if (storedPrincipal == null) return;
        final restoredToken = await store.readCredential(
          '$authKey.$storedPrincipal',
        );
        if (!current(g) ||
            !identical(api, requestApi) ||
            restoredToken == null) {
          return;
        }
        requestApi.token = restoredToken;
        restoredPrincipal = storedPrincipal;
      }
      final user = await requestApi.send(
        'GET',
        admin ? '/admin/me' : '/auth/status',
      );
      if (!current(g)) return;
      await _acceptIdentity(
        user.containsKey('user') ? object(user['user']) : user,
        mustChange: user['must_change_password'] == true,
      );
      if (!current(g)) return;
      if (!requiresPasswordChange) {
        await _restoreCache(g);
        await refresh();
      }
    } on ApiException catch (e) {
      if (current(g) && e.status != 401) error = e.message;
      if (current(g) && e.status == 401) {
        await _localLogout(restoredPrincipal: restoredPrincipal);
        error = 'Your session is no longer valid. Please log in again.';
      }
    } catch (_) {
      if (current(g)) {
        error = 'Could not restore your session. Please log in again.';
      }
    } finally {
      if (current(g)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _acceptIdentity(Json user, {bool mustChange = false}) async {
    final id = user['id']?.toString();
    if (id == null || id.isEmpty) {
      throw const ApiException(
        'IDENTITY',
        'The server did not return an account identity.',
      );
    }
    principalId = id;
    profile = user;
    displayName =
        user['display_name']?.toString() ?? (admin ? 'Administrator' : '');
    final phone = user['phone_e164']?.toString() ?? '';
    maskedPhone = phone.length > 4
        ? '${phone.substring(0, 3)} •••••• ${phone.substring(phone.length - 4)}'
        : '';
    requiresPasswordChange =
        !admin && (mustChange || user['must_change_password'] == true);
    signedIn = true;
    route = requiresPasswordChange
        ? 'temporary'
        : admin
        ? 'admin-catalog'
        : 'today';
  }

  Future<bool> authenticate({
    required String login,
    required String password,
    String? name,
    bool asAdmin = false,
  }) async {
    if (busy || loading) return false;
    final g = ++generation;
    busy = true;
    loading = false;
    error = null;
    admin = asAdmin;
    notifyListeners();
    try {
      final result = await api.send(
        'POST',
        asAdmin
            ? '/admin/auth/login'
            : name == null
            ? '/auth/login'
            : '/auth/signup',
        body: {
          asAdmin ? 'admin_id' : 'phone': asAdmin
              ? login.trim()
              : '+91${login.trim()}',
          'password': password,
          if (name != null) 'display_name': name.trim(),
        },
      );
      if (!current(g)) return false;
      final token = _responseToken(result);
      _clearPersonal();
      await _acceptIdentity(
        object(result['user']),
        mustChange: result['must_change_password'] == true,
      );
      api.token = token;
      await _writeCredential();
      if (!requiresPasswordChange) await refresh();
      return current(g);
    } catch (e) {
      if (current(g)) error = message(e);
      return false;
    } finally {
      if (current(g)) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> deleteAccount(String password, String confirmation) async {
    if (busy || admin || !signedIn) return false;
    if (password.isEmpty || confirmation != 'DELETE') {
      error = 'Enter your current password and type DELETE to confirm.';
      notifyListeners();
      return false;
    }
    final g = generation;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await api.send(
        'DELETE',
        '/auth/account',
        body: {'current_password': password, 'confirmation': confirmation},
      );
      if (current(g)) {
        try {
          await _localLogout();
        } catch (_) {
          // The server already confirmed deletion. A device-storage failure
          // must not turn that permanent outcome into a request to retry it.
          if (current(g + 1)) {
            error =
                'Your account was deleted, but some saved data could not be '
                'removed from this device. Please clear this app’s storage in '
                'device settings (or this site’s browser data) to finish cleanup.';
            notifyListeners();
          }
        }
      }
      return true;
    } catch (e) {
      if (current(g)) {
        error = e is ApiException && e.status == 0
            ? 'Deletion could not be confirmed. Check your connection and try signing in before retrying.'
            : message(e);
        busy = false;
        notifyListeners();
      }
      return false;
    }
  }

  Future<bool> changePassword(String old, String next) => run(() async {
    final g = generation;
    final data = await api.send(
      'POST',
      '/auth/change-password',
      body: {'current_password': old, 'new_password': next},
    );
    if (!current(g)) return;
    api.token = _responseToken(data);
    await _writeCredential();
    if (!current(g)) return;
    requiresPasswordChange = false;
    route = 'today';
  });
  String message(Object e) => e is ApiException
      ? e.message
      : e is FormatException
      ? e.message
      : 'The request could not be completed. Please try again.';
  Future<bool> run(Future<void> Function() action, {bool reload = true}) async {
    if (busy) return false;
    final g = generation;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
      if (!current(g)) return false;
      if (reload) await refresh();
      return true;
    } catch (e) {
      if (current(g)) {
        error = message(e);
        if (e is ApiException && e.code == 'PASSWORD_CHANGE_REQUIRED') {
          requirePasswordChange();
        }
        if (e is ApiException && e.status == 401) {
          await _localLogout();
          error = 'Your session is no longer valid. Please log in again.';
        }
      }
      return false;
    } finally {
      if (current(g)) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh() async {
    if (!signedIn || requiresPasswordChange) return;
    final g = generation;
    final a = api;
    try {
      if (admin) {
        final results = await Future.wait([
          a.all('/admin/exercises'),
          extendedFeatures
              ? a.all('/admin/image-generations')
              : Future.value(<Json>[]),
          extendedFeatures ? a.all('/admin/reports') : Future.value(<Json>[]),
        ]);
        if (!current(g)) return;
        adminRows = results[0];
        jobRows = results[1];
        reportRows = results[2];
      } else {
        final results = await Future.wait<dynamic>([
          a.send('GET', '/me'),
          a.send('GET', '/today'),
          a.all('/habits'),
          a.all('/exercises'),
          a.all('/me/tracked-exercises'),
          a.all(
            '/workouts',
            query: {
              'from': dateKey(istNow.subtract(const Duration(days: 365))),
              'to': dateKey(istNow.add(const Duration(days: 1))),
            },
          ),
          a.all('/reminders'),
          a.all('/summaries', query: {'status': 'saved'}),
          extendedFeatures
              ? a.all('/peer-connections')
              : Future.value(<Json>[]),
          a.send(
            'GET',
            '/progress',
            query: {
              'from': dateKey(weekStart),
              'to': dateKey(
                weekStart
                        .add(const Duration(days: 7))
                        .isAfter(istNow.add(const Duration(days: 1)))
                    ? istNow.add(const Duration(days: 1))
                    : weekStart.add(const Duration(days: 7)),
              ),
            },
          ),
        ]);
        if (!current(g)) return;
        profile = results[0] as Json;
        today = results[1] as Json;
        habitRows = results[2] as List<Json>;
        catalog = results[3] as List<Json>;
        trackedRows = results[4] as List<Json>;
        workoutRows = results[5] as List<Json>;
        reminderRows = results[6] as List<Json>;
        summaryRows = results[7] as List<Json>;
        connectionRows = results[8] as List<Json>;
        aggregate = results[9] as Json;
        displayName = profile['display_name']?.toString() ?? '';
      }
      offline = false;
      await persist();
    } catch (e) {
      if (current(g)) {
        offline = true;
        error = message(e);
      }
      rethrow;
    } finally {
      if (current(g)) notifyListeners();
    }
  }

  Json get _cache => {
    'profile': profile,
    'today': today,
    'habits': habitRows,
    'catalog': catalog,
    'tracked': trackedRows,
    'workouts': workoutRows,
    'reminders': reminderRows,
    'summaries': summaryRows,
    'connections': connectionRows,
    'aggregate': aggregate,
    'draft': {
      'id': draftId,
      'version': draftVersion,
      'started': workoutStarted?.toUtc().toIso8601String(),
      'finished': draftFinished,
      'payload': draftPayload,
      'exercises': draftExercises,
      'sets': draftSets
          .map(
            (s) => {
              'exercise_id': s.exerciseId,
              'load': s.load,
              'reps': s.reps,
              'seconds': s.seconds,
              'completed': s.completed,
            },
          )
          .toList(),
    },
  };
  Future<void> persist() {
    if (principalId == null || admin) return Future<void>.value();
    final g = generation,
        id = principalId,
        key = cacheKey,
        value = jsonEncode(_cache);
    final task = _cacheWrites.catchError((Object _) {}).then((_) async {
      if (!current(g) || principalId != id) return;
      await store.write(key, value);
    });
    _cacheWrites = task;
    return task;
  }

  Future<void> _restoreCache(int g) async {
    if (admin) return;
    final raw = await store.read(cacheKey);
    if (!current(g) || raw == null) return;
    final data = object(jsonDecode(raw));
    today = object(data['today']);
    habitRows = objects(data['habits']);
    catalog = objects(data['catalog']);
    trackedRows = objects(data['tracked']);
    workoutRows = objects(data['workouts']);
    reminderRows = objects(data['reminders']);
    summaryRows = objects(data['summaries']);
    connectionRows = objects(data['connections']);
    aggregate = object(data['aggregate']);
    final draft = object(data['draft']);
    draftId = draft['id'] as String?;
    draftVersion = (draft['version'] as num?)?.toInt() ?? 0;
    workoutStarted = DateTime.tryParse(draft['started']?.toString() ?? '');
    draftFinished = draft['finished'] as String?;
    draftPayload = draft['payload'] == null ? null : object(draft['payload']);
    for (final entry in object(draft['exercises']).entries) {
      draftExercises[entry.key] = object(entry.value);
    }
    draftSets.addAll(
      objects(draft['sets']).map(
        (s) => WorkoutSet(
          s['exercise_id'] as String,
          load: (s['load'] as num).toDouble(),
          reps: s['reps'] as int,
          seconds: s['seconds'] as int,
          completed: s['completed'] == true,
        ),
      ),
    );
    offline = true;
  }

  void _clearPersonal() {
    profile = {};
    today = {};
    aggregate = {};
    peerStats = {};
    selectedSnapshot = {};
    habitRows = [];
    catalog = [];
    trackedRows = [];
    workoutRows = [];
    reminderRows = [];
    summaryRows = [];
    connectionRows = [];
    adminRows = [];
    jobRows = [];
    reportRows = [];
    selectedRow = null;
    invite = null;
    foundUser = null;
    principalId = null;
    displayName = '';
    maskedPhone = '';
    draftSets.clear();
    workoutStarted = null;
    draftId = null;
    draftVersion = 0;
    draftFinished = null;
    draftPayload = null;
    draftExercises.clear();
    _summaryRequestId = null;
    _summaryRequestWeek = null;
    _generationRequests.clear();
    _resetRequests.clear();
    offline = false;
  }

  String _responseToken(Json data) {
    final token = data['token'];
    if (token is! String || token.isEmpty) {
      throw const ApiException(
        'SESSION_UNSUPPORTED',
        'This server does not support token login. Update the backend and try again.',
      );
    }
    return token;
  }

  Future<void> _writeCredential() async {
    if (principalId == null || api.token == null) return;
    await store.writeCredential('$authKey.$principalId', api.token);
    await store.writeCredential(
      authKey,
      jsonEncode({'principal': principalId}),
    );
  }

  Future<void> _forgetCredential({
    String? expectedToken,
    String? expectedId,
  }) async {
    final raw = await store.readCredential(authKey);
    final id = raw == null
        ? principalId
        : object(jsonDecode(raw))['principal'] as String?;
    if (expectedToken != null &&
        (id != expectedId ||
            await store.readCredential('$authKey.$id') != expectedToken)) {
      return;
    }
    Object? failure;
    final cleanup = <Future<void> Function()>[
      if (id != null) ...[
        () => store.writeCredential('$authKey.$id', null),
        () => store.write(
          'fittribe.cache.$serverKey.${admin ? 'admin' : 'user'}.$id',
          null,
        ),
      ],
      () async {
        // Storage awaits can let another tab sign in. Retain its new pointer
        // and token even when one of our earlier cleanup writes failed.
        if (expectedToken != null) {
          if (await store.readCredential(authKey) != raw) return;
          final token = await store.readCredential('$authKey.$id');
          if (token != null && token != expectedToken) return;
        }
        await store.writeCredential(authKey, null);
      },
    ];
    for (final remove in cleanup) {
      try {
        await remove();
      } catch (e) {
        failure ??= e;
      }
    }
    if (failure != null) throw failure;
  }

  Future<void> _localLogout({
    bool keepBusy = false,
    bool forgetCredential = true,
    String? restoredPrincipal,
  }) async {
    final outgoingToken = api.token;
    final outgoingId = principalId ?? restoredPrincipal;
    final oldCache =
        'fittribe.cache.$serverKey.${admin ? 'admin' : 'user'}.$outgoingId';
    generation++;
    busy = true;
    signedIn = false;
    requiresPasswordChange = false;
    loading = false;
    route = admin ? 'admin-login' : 'login';
    api.token = null;
    _clearPersonal();
    notifyListeners();
    // Drain acknowledged in-flight writes before deleting, and skip queued writes
    // whose generation was invalidated above.
    await _cacheWrites.catchError((Object _) {});
    Object? failure;
    try {
      if (forgetCredential && outgoingToken != null) {
        try {
          await _forgetCredential(
            expectedToken: outgoingToken,
            expectedId: outgoingId,
          );
        } catch (e) {
          failure = e;
        }
      }
      // Cache removal still runs when credential storage cannot be accessed.
      try {
        await store.write(oldCache, null);
      } catch (e) {
        failure ??= e;
      }
    } finally {
      busy = keepBusy;
      notifyListeners();
    }
    if (failure != null) throw failure;
  }

  @override
  void logout() {
    signOut();
  }

  Future<bool> signOut({bool everywhere = false}) async {
    if (busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    final requestApi = api;
    final path = admin
        ? '/admin/auth/logout'
        : everywhere
        ? '/auth/logout-all'
        : '/auth/logout';
    try {
      if (!everywhere) {
        // Local logout erases the device/browser credential, even without a network.
        // The optional server call records the event; it does not revoke tokens.
        unawaited(
          requestApi
              .send('POST', path, body: {})
              .then<void>((_) {}, onError: (Object _) {}),
        );
        await _localLogout();
      } else {
        // Global revocation requires server confirmation.
        await requestApi.send('POST', path, body: {});
        await _localLogout();
      }
      return true;
    } catch (e) {
      error = message(e);
      busy = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> applyConfig(DeviceConfig next) async {
    if (!canSwitchEndpoint) {
      error = draftSets.isNotEmpty
          ? 'Finish or discard the workout before changing servers.'
          : 'Wait for the current operation to finish.';
      notifyListeners();
      return false;
    }
    busy = true;
    notifyListeners();
    final oldApi = api;
    try {
      await _localLogout(keepBusy: true);
      await store.write(
        'fittribe.config',
        jsonEncode(next.toJson()),
        secret: false,
      );
      oldApi.client.close();
      api = HealthApi(next);
      error = null;
      await _forgetCredential();
      busy = false;
      notifyListeners();
      return true;
    } catch (e) {
      error = message(e);
      busy = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> saveHabitRow(
    Json? old, {
    required String name,
    required bool numeric,
    required String unit,
    required double target,
    required List<int> weekdays,
    required bool reminder,
    required String time,
  }) => run(() async {
    final data = await api.send(
      old == null ? 'POST' : 'PATCH',
      old == null ? '/habits' : '/habits/${old['id']}',
      body: {
        if (old != null) 'expected_version': old['version'],
        'name': name,
        'target_value': numeric ? target : 1,
        'weekdays': weekdays.map((d) => (d + 1) % 7).toList(),
        if (old == null) ...{
          'kind': numeric ? 'count' : 'binary',
          'unit': numeric ? unit : '',
          'start_date': dateKey(istNow),
        },
      },
    );
    // Retain the acknowledged habit identity if a subsequent reminder request fails.
    selectedRow = data;
    route = 'habit-detail';
    final existing = reminderRows
        .where((r) => r['habit_id'] == data['id'])
        .firstOrNull;
    if (existing != null || reminder) {
      await api.send(
        existing == null ? 'POST' : 'PATCH',
        existing == null ? '/reminders' : '/reminders/${existing['id']}',
        body: {
          if (existing == null) ...{
            'habit_id': data['id'],
            'timezone': 'Asia/Kolkata',
          } else
            'expected_version': existing['version'],
          'enabled': reminder,
          'local_time': time,
        },
      );
    }
    route = 'habits';
  });
  Future<bool> archiveHabit(Json h) => run(() async {
    await api.send(
      'POST',
      '/habits/${h['id']}/archive',
      body: {'expected_version': h['version']},
    );
    route = 'habits';
  });
  Future<bool> logHabit(Json h, double value) => run(() async {
    final row = objects(
      today['date'] == dateKey(istNow) ? today['habits'] : null,
    ).where((r) => r['id'] == h['id']).firstOrNull;
    final logs = row == null
        ? await api.all(
            '/habits/${h['id']}/logs',
            query: {
              'from': dateKey(istNow),
              'to': dateKey(istNow.add(const Duration(days: 1))),
            },
          )
        : <Json>[];
    await api.send(
      'PUT',
      '/habits/${h['id']}/logs/${dateKey(istNow)}',
      body: {
        'expected_version':
            row?['log_version'] ?? logs.firstOrNull?['version'] ?? 0,
        'value': value,
      },
    );
  });
  Future<bool> track(Json e, bool selected) => run(() async {
    await api.send(
      selected ? 'PUT' : 'DELETE',
      '/me/tracked-exercises/${e['id']}',
      body: selected ? {} : null,
    );
  });
  List<Json> get completedWorkouts =>
      workoutRows.where((w) => w['status'] == 'completed').toList()..sort(
        (a, b) => (DateTime.tryParse('${b['finished_at']}') ?? DateTime(1970))
            .compareTo(
              DateTime.tryParse('${a['finished_at']}') ?? DateTime(1970),
            ),
      );
  Json exercise(String id) =>
      catalog.where((e) => e['id'] == id).firstOrNull ??
      trackedRows.where((e) => e['exercise_id'] == id).firstOrNull ??
      draftExercises[id] ??
      {'id': id, 'name': 'Unavailable exercise'};
  void beginWorkout([String? exerciseId]) {
    if (draftSets.isEmpty) {
      final id = exerciseId ?? catalog.firstOrNull?['id'] as String?;
      if (id == null) {
        error = 'No published exercises are available yet.';
        notifyListeners();
        return;
      }
      draftId = const Uuid().v4();
      draftVersion = 0;
      draftFinished = null;
      draftPayload = null;
      draftExercises.clear();
      workoutStarted = DateTime.now().toUtc();
      draftSets.add(WorkoutSet(id));
    }
    route = 'workout';
    changed();
  }

  @override
  void changed() {
    for (final set in draftSets) {
      draftExercises.putIfAbsent(
        set.exerciseId,
        () => Map.of(exercise(set.exerciseId)),
      );
    }
    persist().catchError((Object e) {
      error = 'Could not save your draft on this device.';
      notifyListeners();
    });
    notifyListeners();
  }

  Future<bool> completeWorkout() => run(() async {
    final done = draftSets.where((s) => s.completed).toList();
    if (done.isEmpty) {
      throw const ApiException(
        'VALIDATION',
        'Complete at least one set before saving.',
      );
    }
    for (final set in done) {
      final type = exercise(set.exerciseId)['tracking_type'];
      final invalid = type == 'duration'
          ? set.seconds < 1 || set.seconds > 86400
          : set.reps < 1 ||
                set.reps > 100000 ||
                (type == 'reps_load' &&
                    (!set.load.isFinite || set.load < 0 || set.load > 10000));
      if (invalid || type == null) {
        throw const ApiException(
          'VALIDATION',
          'Enter valid positive repetitions or seconds and a nonnegative load before saving.',
        );
      }
    }
    draftId ??= const Uuid().v4();
    workoutStarted ??= DateTime.now().toUtc();
    draftFinished ??= istTimestamp(DateTime.now());
    final ids = done.map((s) => s.exerciseId).toSet();
    draftPayload ??= {
      'expected_version': 0,
      'started_at': istTimestamp(workoutStarted!),
      'exercises': [
        for (final id in ids)
          {
            'exercise_id': id,
            'sets': [
              for (final set in done.where((set) => set.exerciseId == id))
                switch (exercise(id)['tracking_type']) {
                  'duration' => {'duration_seconds': set.seconds},
                  'reps_only' => {'reps': set.reps},
                  _ => {'reps': set.reps, 'load_kg': set.load},
                },
            ],
          },
      ],
    };
    await persist();
    if (draftVersion == 0) {
      try {
        final saved = await api.send(
          'PUT',
          '/workouts/$draftId',
          body: draftPayload,
        );
        draftVersion = saved['version'] as int;
        await persist();
      } on ApiException catch (e) {
        if (e.status == 400 || e.status == 422) {
          draftFinished = null;
          draftPayload = null;
          await persist();
        }
        rethrow;
      }
    }
    final completed = await api.send(
      'POST',
      '/workouts/$draftId/complete',
      body: {'expected_version': draftVersion, 'finished_at': draftFinished},
    );
    selectedRow = completed;
    draftSets.clear();
    workoutStarted = null;
    draftId = null;
    draftVersion = 0;
    draftFinished = null;
    draftPayload = null;
    draftExercises.clear();
    await persist();
    route = 'workout-saved';
  });
  Future<bool> discardDraft() => run(() async {
    if (draftFinished != null && draftId != null) {
      try {
        final saved = await api.send('GET', '/workouts/$draftId');
        if (saved['status'] == 'completed') {
          throw const ApiException(
            'COMPLETED',
            'This workout already completed on the server. Retry saving to retrieve the confirmation.',
          );
        }
        draftVersion = (saved['version'] as num?)?.toInt() ?? draftVersion;
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
      }
    }
    if (draftVersion > 0) {
      await api.send(
        'POST',
        '/workouts/$draftId/discard',
        body: {'expected_version': draftVersion},
      );
    }
    draftSets.clear();
    workoutStarted = null;
    draftId = null;
    draftVersion = 0;
    draftFinished = null;
    draftPayload = null;
    draftExercises.clear();
    await persist();
    route = 'today';
  });
  Future<bool> previewSummary() => run(() async {
    final week = dateKey(weekStart);
    if (_summaryRequestWeek != week) {
      _summaryRequestWeek = week;
      _summaryRequestId = const Uuid().v4();
    }
    try {
      selectedSnapshot = await api.send(
        'POST',
        '/summaries/preview',
        body: {'request_id': _summaryRequestId, 'week_start': week},
      );
    } on ApiException catch (e) {
      if (e.status == 410) {
        _summaryRequestId = null;
        _summaryRequestWeek = null;
      }
      rethrow;
    }
    _summaryRequestId = null;
    _summaryRequestWeek = null;
    route = 'summary-preview';
  }, reload: false);
  Future<bool> saveSnapshot() => run(() async {
    selectedSnapshot = await api.send(
      'POST',
      '/summaries/${selectedSnapshot['id']}/save',
      body: {},
    );
    route = 'saved-summary';
  });
  Future<bool> fetchSummary(Json row) => run(() async {
    selectedSnapshot = await api.send('GET', '/summaries/${row['id']}');
    route = 'saved-summary';
  }, reload: false);
  Future<void> refreshPeers() async {
    final g = generation;
    final rows = await api.all('/peer-connections');
    if (!current(g)) return;
    connectionRows = rows;
    await persist();
    if (current(g)) notifyListeners();
  }

  Future<bool> sendPhoneInvitation(String phone) => run(() async {
    final number = peerMobileNumber(phone);
    if (number == null) {
      throw const FormatException(
        'Enter a valid 10-digit Indian mobile number.',
      );
    }
    final g = generation;
    await api.send('POST', '/peer-connections', body: {'phone': '+91$number'});
    if (!current(g)) return;
    route = 'peers';
    try {
      await refreshPeers();
    } catch (e) {
      if (!current(g)) return;
      if (e is ApiException &&
          (e.status == 401 || e.code == 'PASSWORD_CHANGE_REQUIRED')) {
        rethrow;
      }
      error = 'Invitation sent. Could not refresh your connections; refresh Peers to see the latest status.';
    }
  }, reload: false);
  Future<bool> createInvite() => run(() async {
    invite = await api.send('POST', '/peer-invites', body: {});
    route = 'invite';
  }, reload: false);
  Future<bool> redeem(String token) => run(() async {
    await api.send(
      'POST',
      '/peer-invites/redeem',
      body: {'token': token.trim()},
    );
    route = 'peers';
  });
  Future<bool> peerAction(Json row, String action) => run(() async {
    await api.send(
      action == 'remove'
          ? 'DELETE'
          : action == 'block'
          ? 'PUT'
          : 'POST',
      action == 'block'
          ? '/blocks/${row['peer_id']}'
          : '/peer-connections/${row['id']}${action == 'remove' ? '' : '/$action'}',
      body: action == 'remove' ? null : {},
    );
    peerStats = {};
    route = 'peers';
  });
  Future<bool> peerProgress(Json row) => run(() async {
    selectedRow = row;
    peerStats = await api.send(
      'GET',
      '/peers/${row['peer_id']}/progress',
      query: {'week_start': dateKey(weekStart)},
    );
    route = 'peer-progress';
  }, reload: false);
  Future<bool> sharing(Json row, Json values) => run(() async {
    await api.send(
      'PUT',
      '/peer-connections/${row['id']}/sharing',
      body: values,
    );
    route = 'peers';
  });
  Future<bool> reportPeer(Json row, String reason, String details) =>
      run(() async {
        await api.send(
          'POST',
          '/reports',
          body: {
            'reported_user_id': row['peer_id'],
            'reason_code': reason,
            'details': details,
          },
        );
        route = 'peers';
      });
  Json adminExercise(String id) => adminRows.firstWhere((e) => e['id'] == id);
  Future<bool> saveExercise(Json? old, Json fields) => run(() async {
    selectedRow = await api.send(
      old == null ? 'POST' : 'PATCH',
      old == null ? '/admin/exercises' : '/admin/exercises/${old['id']}',
      body: {if (old != null) 'expected_version': old['version'], ...fields},
    );
    route = 'admin-editor';
  });
  Future<bool> exerciseAction(Json row, String action) => run(() async {
    selectedRow = await api.send(
      'POST',
      '/admin/exercises/${row['id']}/$action',
      body: {'expected_version': row['version']},
    );
    if (action == 'archive') route = 'admin-catalog';
  });
  Future<bool> uploadImage(Json row, Uint8List bytes, String mime) =>
      run(() async {
        final asset = await api.send(
          'POST',
          '/admin/exercises/${row['id']}/media-upload',
          body: {
            'mime_type': mime,
            'bytes': bytes.length,
            'checksum': sha256.convert(bytes).toString(),
          },
        );
        await api.upload(asset['upload_url'] as String, bytes, mime);
        await api.send(
          'POST',
          '/admin/media/${asset['id']}/finalize',
          body: {'expected_version': row['version']},
        );
        selectedRow = await api.send('GET', '/admin/exercises/${row['id']}');
      });
  Future<bool> generateImage(Json row, String prompt, String style) =>
      run(() async {
        final key = '${row['id']}:${row['version']}:$prompt:$style';
        final requestId = _generationRequests.putIfAbsent(
          key,
          () => const Uuid().v4(),
        );
        await api.send(
          'POST',
          '/admin/exercises/${row['id']}/image-generations',
          body: {
            'request_id': requestId,
            'expected_version': row['version'],
            'prompt': prompt,
            'style': style,
          },
        );
        _generationRequests.remove(key);
        route = 'admin-jobs';
      });
  Future<bool> imageAction(Json job, String action, {String? assetId}) =>
      run(() async {
        await api.send(
          'POST',
          '/admin/image-generations/${job['id']}/$action',
          body: action == 'approve'
              ? {
                  'candidate_asset_id': assetId,
                  'expected_version': adminExercise(
                    job['exercise_id'] as String,
                  )['version'],
                }
              : {},
        );
        route = 'admin-jobs';
      });
  Future<bool> lookupUser(String phone) => run(() async {
    foundUser = null;
    foundUser = await api.send(
      'GET',
      '/admin/users',
      query: {'phone': '+91${phone.trim()}'},
    );
  }, reload: false);
  Future<bool> userAction(String action, Json fields) => run(() async {
    if (action == 'password-reset') {
      final request = Map<String, dynamic>.of(fields)..remove('request_id');
      final key = sha256
          .convert(utf8.encode('${foundUser!['id']}:${jsonEncode(request)}'))
          .toString();
      fields = {
        ...fields,
        'request_id': _resetRequests.putIfAbsent(key, () => const Uuid().v4()),
      };
    }
    await api.send(
      'POST',
      '/admin/users/${foundUser!['id']}/$action',
      body: fields,
    );
    foundUser = null;
  }, reload: false);
}
