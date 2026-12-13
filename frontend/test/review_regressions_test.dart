import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

import 'connected_state_test.dart' show defaults, json, stateWith;

class GateStore extends MemoryStore {
  String? blockedKey;
  final entered = Completer<void>(), release = Completer<void>();
  @override
  Future<void> write(String key, String? value, {bool secret = true}) async {
    if (key == blockedKey && value != null) {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }
    await super.write(key, value, secret: secret);
  }
}

class ReadGateStore extends MemoryStore {
  String? blockedKey;
  final entered = Completer<void>(), release = Completer<void>();
  @override
  Future<String?> read(String key, {bool secret = true}) async {
    final value = await super.read(key, secret: secret);
    if (key == blockedKey) {
      if (!entered.isCompleted) entered.complete();
      await release.future;
    }
    return value;
  }
}

void main() {
  test('workout wire timestamps use whole seconds without rounding into the future', () {
    expect(
      istTimestamp(DateTime.utc(2026, 11, 7, 4, 23, 30, 987, 654)),
      '2026-11-07T09:53:30.000+05:30',
    );
  });
  test('startup token reads cannot overwrite a newer session and login waits for restore', () async {
    final store = ReadGateStore();
    final s = stateWith((r) async => defaults(r), store);
    await store.write(s.authKey, jsonEncode({'principal': 'user-1'}));
    store.blockedKey = '${s.authKey}.user-1';
    await store.write(store.blockedKey!, 'old-token');
    final startup = s.initialize();
    await store.entered.future;
    expect(
      await s.authenticate(login: '9876543210', password: 'longpassword'),
      isFalse,
    );
    s.generation++;
    s.api.token = 'new-token';
    store.release.complete();
    await startup;
    expect(s.api.token, 'new-token');
  });
  test(
    'terminal expired preview retry releases the request ID for the next click',
    () async {
      final requests = <String>[];
      final s = stateWith((r) async {
        requests.add('${jsonDecode(r.body)['request_id']}');
        return json({
          'error': {
            'code': requests.length == 1 ? 'TEMPORARY' : 'PREVIEW_EXPIRED',
            'message': 'Preview unavailable',
          },
        }, requests.length == 1 ? 503 : 410);
      });
      await s.previewSummary();
      await s.previewSummary();
      await s.previewSummary();
      expect(requests[0], requests[1]);
      expect(requests[2], isNot(requests[1]));
    },
  );

  test(
    'endpoint configuration remains locked through its persistent write',
    () async {
      final store = GateStore();
      var requests = 0;
      final s = stateWith((r) async {
        requests++;
        return defaults(r);
      }, store);
      store.blockedKey = 'fittribe.config';
      final applying = s.applyConfig(DeviceConfig('https://second.example'));
      await store.entered.future;
      expect(s.busy, isTrue);
      expect(
        await s.authenticate(login: '9876543210', password: 'longpassword'),
        isFalse,
      );
      expect(requests, 0);
      store.release.complete();
      await applying;
      expect(s.busy, isFalse);
    },
  );
  test('startup revocation after identity response tears down restored personal cache', () async {
    final store = MemoryStore();
    final s = stateWith((r) async {
      if (r.url.path.endsWith('/habits')) {
        return json({
          'error': {'code': 'UNAUTHORIZED', 'message': 'Revoked'},
        }, 401);
      }
      return defaults(r);
    }, store);
    await store.write(s.authKey, jsonEncode({'principal': 'user-1'}));
    await store.write('${s.authKey}.user-1', 'revoked-token');
    final oldCache = 'fittribe.cache.${s.serverKey}.user.user-1';
    await store.write(
      oldCache,
      jsonEncode({
        'habits': [
          {'id': 'private', 'name': 'Private cached habit'},
        ],
      }),
    );
    await s.initialize();
    expect(s.signedIn, isFalse);
    expect(s.habitRows, isEmpty);
    expect(s.api.token, isNull);
    expect(store.values[oldCache], isNull);
    expect(s.loading, isFalse);
  });
  test('timeout includes waiting for HTTP response headers', () async {
    final api = HealthApi(
      DeviceConfig('https://test.example', timeoutSeconds: 5),
      client: MockClient((r) => Completer<http.Response>().future),
    );
    await expectLater(
      api.send('GET', '/health/ready').timeout(const Duration(seconds: 6)),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'TIMEOUT')),
    );
  });
  test('web local default follows the browser host for same-site cookies', () {
    expect(
      DeviceConfig.localServerUrl(
        web: true,
        platform: TargetPlatform.linux,
        browserUri: Uri.parse('http://localhost:18082'),
      ),
      'http://localhost:18081',
    );
    expect(
      DeviceConfig.localServerUrl(
        web: true,
        platform: TargetPlatform.linux,
        browserUri: Uri.parse('http://127.0.0.1:18082'),
      ),
      'http://127.0.0.1:18081',
    );
  });
  test('acknowledged summary and generation requests get fresh IDs on later user actions', () async {
    final summaries = <String>[], generations = <String>[];
    final s = stateWith((r) async {
      if (r.url.path.endsWith('/summaries/preview')) {
        summaries.add('${jsonDecode(r.body)['request_id']}');
        return json({'id': 'summary', 'status': 'preview'});
      }
      if (r.url.path.endsWith('/image-generations') && r.method == 'POST') {
        generations.add('${jsonDecode(r.body)['request_id']}');
        return json({'id': 'job', 'status': 'queued'});
      }
      return defaults(r);
    });
    await s.previewSummary();
    await s.previewSummary();
    await s.generateImage(
      {'id': 'e', 'version': 1},
      'Same prompt',
      'Same style',
    );
    await s.generateImage(
      {'id': 'e', 'version': 1},
      'Same prompt',
      'Same style',
    );
    expect(summaries[0], isNot(summaries[1]));
    expect(generations[0], isNot(generations[1]));
  });
  test(
    'logout deletion is a barrier after any delayed personal cache write',
    () async {
      final store = GateStore();
      final s = stateWith((r) async => defaults(r), store)
        ..signedIn = true
        ..principalId = 'user-1';
      final key = s.cacheKey;
      store.blockedKey = key;
      s.habitRows = [
        {'id': 'private', 'name': 'Private habit'},
      ];
      final writing = s.persist();
      await store.entered.future;
      final logout = s.signOut();
      await Future<void>.delayed(Duration.zero);
      store.release.complete();
      await writing;
      await logout;
      expect(store.values[key], isNull);
      expect(s.habitRows, isEmpty);
    },
  );
  test('native local logout succeeds offline and erases credentials', () async {
    final store = MemoryStore();
    final s =
        stateWith((r) async => throw http.ClientException('offline'), store)
          ..signedIn = true
          ..principalId = 'user-1';
    s.api.token = 'secret';
    await store.write(s.authKey, jsonEncode({'principal': 'user-1'}));
    await store.write('${s.authKey}.user-1', 'secret');
    expect(await s.signOut(), isTrue);
    expect(s.signedIn, isFalse);
    expect(s.api.token, isNull);
    expect(store.values.values, isNot(contains('secret')));
  });
  test('current-week progress excludes future scheduled dates', () async {
    String? to;
    final s =
        stateWith((r) async {
            if (r.url.path.endsWith('/progress')) {
              to = r.url.queryParameters['to'];
            }
            return defaults(r);
          })
          ..signedIn = true
          ..principalId = 'user-1';
    await s.refresh();
    expect(to, dateKey(istNow.add(const Duration(days: 1))));
  });
  test(
    'definite rejected workout PUT unlocks editing without deleting sets',
    () async {
      final s = stateWith(
        (r) async => json({
          'error': {'code': 'INVALID', 'message': 'Invalid set'},
        }, 422),
      );
      s.catalog = [
        {'id': 'e', 'tracking_type': 'reps_only'},
      ];
      s.beginWorkout('e');
      s.draftSets.single.completed = true;
      expect(await s.completeWorkout(), isFalse);
      expect(s.draftFinished, isNull);
      expect(s.draftSets, hasLength(1));
      expect(s.draftVersion, 0);
    },
  );
}
