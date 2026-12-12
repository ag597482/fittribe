import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

http.Response json(Object data, [int code = 200]) =>
    http.Response(jsonEncode(data), code);
http.Response defaults(http.Request r) {
  if (r.url.path.endsWith('/auth/login') || r.url.path.endsWith('/auth/signup')) {
    return json({
      'user': {'id': 'user-1', 'display_name': 'Real user'},
      'token': 'secret-token',
    });
  }
  if (r.url.path.endsWith('/auth/logout') ||
      r.url.path.endsWith('/auth/logout-all')) {
    return json({});
  }
  if (r.url.path.endsWith('/me') || r.url.path.endsWith('/auth/status')) {
    return json({'id': 'user-1', 'display_name': 'Real user'});
  }
  if (r.url.path.endsWith('/today')) {
    return json({
      'habits': [],
      'habit_totals': {'scheduled': 0, 'completed': 0},
    });
  }
  if (r.url.path.endsWith('/progress')) {
    return json({'habits': {}, 'workouts': {}});
  }
  return json({'items': [], 'next_cursor': ''});
}

ConnectedState stateWith(
  Future<http.Response> Function(http.Request) handler, [
  MemoryStore? store,
]) => ConnectedState(
  extendedFeatures: true,
  store: store ?? MemoryStore(),
  api: HealthApi(
    DeviceConfig('https://test.example'),
    client: MockClient(handler),
  ),
)..loading = false;
void main() {
  test('signup sends display name and phone then persists principal scoped credential', () async {
    final store = MemoryStore();
    final requests = <http.Request>[];
    final s = stateWith((r) async {
      requests.add(r);
      return defaults(r);
    }, store);
    expect(
      await s.authenticate(
        login: '9876543210',
        password: 'longpassword',
        name: 'Asha',
      ),
      isTrue,
    );
    expect(jsonDecode(requests.first.body), {
      'phone': '+919876543210',
      'password': 'longpassword',
      'display_name': 'Asha',
    });
    expect(s.displayName, 'Real user');
    expect(
      store.values.entries
          .where((e) => e.value.contains('secret-token'))
          .single
          .key,
      contains('user-1'),
    );
    expect(
      requests
          .skip(1)
          .every((r) => r.headers['Authorization'] == 'Bearer secret-token'),
      isTrue,
    );
  });
  test('endpoint switch clears old cache credentials and persists only validated config', () async {
    final store = MemoryStore();
    final s = stateWith((r) async => defaults(r), store);
    await s.authenticate(login: '9876543210', password: 'longpassword');
    final oldCache = s.cacheKey;
    expect(store.values[oldCache], isNotNull);
    expect(
      await s.applyConfig(
        DeviceConfig('https://second.example', timeoutSeconds: 30),
      ),
      isTrue,
    );
    expect(s.signedIn, isFalse);
    expect(s.profile, isEmpty);
    expect(s.api.token, isNull);
    expect(store.values[oldCache], isNull);
    expect(store.values.values.any((v) => v.contains('secret-token')), isFalse);
    expect(
      jsonDecode(store.values['fittribe.config']!)['baseUrl'],
      'https://second.example/api/v1',
    );
  });
  test('active workout blocks endpoint switching', () async {
    final s = stateWith((r) async => defaults(r));
    s.catalog = [
      {'id': 'a', 'tracking_type': 'reps_only'},
    ];
    s.beginWorkout('a');
    expect(
      await s.applyConfig(DeviceConfig('https://second.example')),
      isFalse,
    );
    expect(s.config.baseUrl, 'https://test.example/api/v1');
    expect(s.draftSets, hasLength(1));
  });
  test('stale refresh cannot repopulate data after logout', () async {
    final delayed = Completer<http.Response>();
    var delay = false;
    final s = stateWith((r) async {
      if (delay && r.url.path.endsWith('/habits')) return delayed.future;
      return defaults(r);
    });
    await s.authenticate(login: '9876543210', password: 'longpassword');
    delay = true;
    final pending = s.refresh();
    await Future<void>.delayed(Duration.zero);
    await s.signOut();
    delayed.complete(
      json({
        'items': [
          {'id': 'private', 'name': 'Private habit'},
        ],
        'next_cursor': '',
      }),
    );
    await pending;
    expect(s.habitRows, isEmpty);
    expect(s.principalId, isNull);
    expect(s.signedIn, isFalse);
  });
  test(
    'restricted session restoration uses auth status without loading full data',
    () async {
      final requests = <String>[];
      final store = MemoryStore();
      final s = stateWith((r) async {
        requests.add(r.url.path);
        return json({
          'id': 'user-1',
          'display_name': 'Asha',
          'must_change_password': true,
        });
      }, store);
      await store.write(s.authKey, jsonEncode({'principal': 'user-1'}));
      await store.write('${s.authKey}.user-1', 'restricted-token');
      await s.initialize();
      expect(s.requiresPasswordChange, isTrue);
      expect(s.route, 'temporary');
      expect(requests, ['/api/v1/auth/status']);
      expect(s.habitRows, isEmpty);
    },
  );
  test(
    'habit create maps Monday indexes and reminder payload to backend',
    () async {
      final mutations = <http.Request>[];
      final s = stateWith((r) async {
        if (r.method == 'POST' && r.url.path.endsWith('/habits')) {
          mutations.add(r);
          return json({'id': 'habit-1', 'version': 1});
        }
        if (r.method == 'POST' && r.url.path.endsWith('/reminders')) {
          mutations.add(r);
          return json({'id': 'reminder-1'});
        }
        return defaults(r);
      });
      s.signedIn = true;
      s.principalId = 'user-1';
      expect(
        await s.saveHabitRow(
          null,
          name: 'Walk',
          numeric: true,
          unit: 'steps',
          target: 5000,
          weekdays: [0, 2, 6],
          reminder: true,
          time: '08:30:00',
        ),
        isTrue,
      );
      expect(jsonDecode(mutations[0].body)['weekdays'], [1, 3, 0]);
      expect(jsonDecode(mutations[0].body)['start_date'], dateKey(istNow));
      expect(jsonDecode(mutations[1].body), {
        'habit_id': 'habit-1',
        'timezone': 'Asia/Kolkata',
        'enabled': true,
        'local_time': '08:30:00',
      });
    },
  );
  test(
    'workout retries preserve UUID timestamp typed sets and unsent state',
    () async {
      final requests = <http.Request>[];
      var failComplete = true;
      final s = stateWith((r) async {
        if (r.method == 'PUT' && r.url.path.contains('/workouts/')) {
          requests.add(r);
          return json({'version': 1});
        }
        if (r.url.path.endsWith('/complete')) {
          requests.add(r);
          if (failComplete) {
            return json({
              'error': {'code': 'TEMPORARY', 'message': 'Try again'},
            }, 500);
          }
          return json({'id': 'done', 'status': 'completed'});
        }
        return defaults(r);
      });
      s.signedIn = true;
      s.principalId = 'user-1';
      s.catalog = [
        {'id': 'load', 'tracking_type': 'reps_load'},
        {'id': 'reps', 'tracking_type': 'reps_only'},
        {'id': 'duration', 'tracking_type': 'duration'},
      ];
      s.beginWorkout('load');
      s.draftSets.single.completed = true;
      s.draftSets.addAll([
        WorkoutSet('reps', reps: 12, completed: true),
        WorkoutSet('duration', seconds: 45, completed: true),
        WorkoutSet('load', reps: 99),
      ]);
      expect(await s.completeWorkout(), isFalse);
      expect(s.draftSets, hasLength(4));
      expect(s.workoutRows, isEmpty);
      final body = jsonDecode(requests[0].body);
      expect(body['expected_version'], 0);
      expect(body['started_at'], endsWith('+05:30'));
      expect(body['exercises'][1]['sets'], [
        {'reps': 12},
      ]);
      expect(body['exercises'][2]['sets'], [
        {'duration_seconds': 45},
      ]);
      failComplete = false;
      expect(await s.completeWorkout(), isTrue);
      expect(requests.where((r) => r.method == 'PUT'), hasLength(1));
      expect(requests[1].url, requests[2].url);
      expect(requests[1].body, requests[2].body);
      expect(s.draftSets, isEmpty);
      expect(s.route, 'workout-saved');
    },
  );
  test(
    'invalid workout input remains editable and is never submitted',
    () async {
      var requests = 0;
      final s = stateWith((r) async {
        requests++;
        return defaults(r);
      });
      s.catalog = [
        {'id': 'reps', 'tracking_type': 'reps_only'},
      ];
      s.beginWorkout('reps');
      s.draftSets.single
        ..completed = true
        ..reps = 0;
      expect(await s.completeWorkout(), isFalse);
      expect(requests, 0);
      expect(s.draftFinished, isNull);
    },
  );
  test(
    'summary retry preserves request UUID and sends dynamic Monday',
    () async {
      final bodies = <Json>[];
      final s = stateWith((r) async {
        bodies.add(object(jsonDecode(r.body)));
        return json({
          'error': {'message': 'Unavailable'},
        }, 503);
      });
      await s.previewSummary();
      await s.previewSummary();
      expect(bodies[0], bodies[1]);
      expect(bodies[0]['week_start'], dateKey(monday));
      s.weekStart = monday.subtract(const Duration(days: 7));
      await s.previewSummary();
      expect(bodies[2]['request_id'], isNot(bodies[0]['request_id']));
    },
  );
  test('pagination consumes next cursor and rejects repeated cursor', () async {
    var count = 0;
    final api = HealthApi(
      DeviceConfig('https://test.example'),
      client: MockClient((r) async {
        count++;
        return json({
          'items': [
            {'id': '$count'},
          ],
          'next_cursor': 'repeated',
        });
      }),
    );
    await expectLater(api.all('/habits'), throwsA(isA<ApiException>()));
    expect(count, 2);
  });
  test('IST timestamp uses fixed offset independent of host timezone', () {
    expect(
      istTimestamp(DateTime.utc(2026, 11, 6, 20)),
      '2026-11-07T01:30:00.000+05:30',
    );
    expect(
      istDisplay('2026-11-06T20:00:00Z'),
      contains('7 Nov 2026, 1:30 AM IST'),
    );
  });
}
