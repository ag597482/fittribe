import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

import 'connected_state_test.dart' show defaults, json;

class CrossTabStore extends MemoryStore {
  final changes = StreamController<String>.broadcast();
  Completer<void>? readGate;
  @override
  Future<String?> readCredential(String key) async {
    await readGate?.future;
    return super.readCredential(key);
  }
  @override
  Stream<String> get credentialChanges => changes.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'browser persists only session credentials, not private cache',
    () async {
      SharedPreferences.setMockInitialValues({});
      final first = DeviceStore(isWeb: true);
      await first.writeCredential('auth.test', 'session-token');
      await first.write('private-cache', 'health data');
      final restarted = DeviceStore(isWeb: true);
      expect(await restarted.readCredential('auth.test'), 'session-token');
      expect(await restarted.read('private-cache'), isNull);
      await restarted.writeCredential('auth.test', null);
      expect(
        await DeviceStore(isWeb: true).readCredential('auth.test'),
        isNull,
      );
    },
  );
  test(
    'API explicitly negotiates bearer responses for browser requests',
    () async {
      final api = HealthApi(
        DeviceConfig('https://test.example'),
        client: MockClient((r) async {
          expect(r.headers['X-Auth-Mode'], 'bearer');
          expect(r.headers['Authorization'], 'Bearer test-token');
          return json({});
        }),
      )..token = 'test-token';
      await api.send('GET', '/auth/status');
    },
  );
  test('web session restores after reload and local logout clears persistent token offline', () async {
    SharedPreferences.setMockInitialValues({});
    ConnectedState makeState({bool offline = false}) => ConnectedState(
      store: DeviceStore(isWeb: true),
      api: HealthApi(
        DeviceConfig('https://test.example'),
        client: MockClient((r) async {
          if (offline) throw http.ClientException('offline');
          if (!r.url.path.endsWith('/auth/login')) {
            expect(r.headers['Authorization'], 'Bearer secret-token');
          }
          return defaults(r);
        }),
      ),
    )..loading = false;
    final first = makeState();
    expect(
      await first.authenticate(login: '9876543210', password: 'longpassword'),
      isTrue,
    );
    final restored = makeState();
    await restored.initialize();
    expect(restored.signedIn, isTrue);
    expect(restored.api.token, 'secret-token');
    final admin = makeState();
    await admin.initialize(adminEntry: true);
    expect(admin.signedIn, isFalse);
    restored.api = HealthApi(
      restored.config,
      client: MockClient((r) async => throw http.ClientException('offline')),
    )..token = restored.api.token;
    expect(await restored.signOut(), isTrue);
    expect(
      await DeviceStore(isWeb: true).readCredential(restored.authKey),
      isNull,
    );
    final loggedOut = makeState();
    await loggedOut.initialize();
    expect(loggedOut.signedIn, isFalse);
  });
  test(
    'web password change replaces stored token and endpoint switch erases it',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = DeviceStore(isWeb: true);
      final s = ConnectedState(
        store: store,
        api: HealthApi(
          DeviceConfig('https://test.example'),
          client: MockClient((r) async {
            if (r.url.path.endsWith('/auth/change-password')) {
              return json({'token': 'replacement'});
            }
            return defaults(r);
          }),
        ),
      )..loading = false;
      await s.authenticate(login: '9876543210', password: 'longpassword');
      final oldKey = s.authKey;
      expect(await s.changePassword('longpassword', 'new-password'), isTrue);
      expect(
        await DeviceStore(isWeb: true).readCredential('$oldKey.user-1'),
        'replacement',
      );
      expect(
        await s.applyConfig(DeviceConfig('https://second.example')),
        isTrue,
      );
      expect(await store.readCredential('$oldKey.user-1'), isNull);
      expect(await store.readCredential(oldKey), isNull);
      expect(s.api.token, isNull);
    },
  );
  test(
    'a cookie-only backend cannot produce a false successful token login',
    () async {
      final s = ConnectedState(
        store: MemoryStore(),
        api: HealthApi(
          DeviceConfig('https://test.example'),
          client: MockClient(
            (r) async => json({
              'user': {'id': 'u'},
            }),
          ),
        ),
      )..loading = false;
      expect(
        await s.authenticate(login: '9876543210', password: 'longpassword'),
        isFalse,
      );
      expect(s.signedIn, isFalse);
      expect(s.error, contains('does not support token login'));
    },
  );
  test('another tab session change clears local state without deleting the new credential', () async {
    final store = CrossTabStore();
    final s = ConnectedState(
      store: store,
      api: HealthApi(
        DeviceConfig('https://test.example'),
        client: MockClient((r) async => defaults(r)),
      ),
    )..loading = false;
    await s.authenticate(login: '9876543210', password: 'longpassword');
    await store.writeCredential('${s.authKey}.user-1', 'another-tab-token');
    store.changes.add('${s.authKey}.user-1');
    await pumpEventQueue();
    expect(s.signedIn, isFalse);
    expect(s.api.token, isNull);
    expect(s.profile, isEmpty);
    expect(
      await store.readCredential('${s.authKey}.user-1'),
      'another-tab-token',
    );
    s.dispose();
    await store.changes.close();
  });
  test('logout cannot erase a replacement credential written during cleanup', () async {
    final store = CrossTabStore();
    final s = ConnectedState(store: store, api: HealthApi(
      DeviceConfig('https://test.example'),
      client: MockClient((r) async => defaults(r)),
    ))..loading = false;
    await s.authenticate(login: '9876543210', password: 'longpassword');
    final key = s.authKey;
    store.readGate = Completer<void>();
    final logout = s.signOut();
    await pumpEventQueue();
    await store.writeCredential('$key.user-1', 'replacement-token');
    store.readGate!.complete();
    await logout;
    expect(await store.readCredential('$key.user-1'), 'replacement-token');
    expect(await store.readCredential(key), isNotNull);
    s.dispose();
    await store.changes.close();
  });
  test('password response cannot resurrect a session invalidated by another tab', () async {
    final store = CrossTabStore();
    final response = Completer<http.Response>();
    final s = ConnectedState(store: store, api: HealthApi(
      DeviceConfig('https://test.example'),
      client: MockClient((r) async => r.url.path.endsWith('/auth/change-password')
        ? response.future : defaults(r)),
    ))..loading = false;
    await s.authenticate(login: '9876543210', password: 'longpassword');
    final key = s.authKey;
    final change = s.changePassword('longpassword', 'next-password');
    await pumpEventQueue();
    await store.writeCredential('$key.user-1', 'other-tab-token');
    store.changes.add('$key.user-1');
    await pumpEventQueue();
    response.complete(json({'token': 'obsolete-response'}));
    expect(await change, isFalse);
    expect(s.api.token, isNull);
    expect(await store.readCredential('$key.user-1'), 'other-tab-token');
    s.dispose();
    await store.changes.close();
  });

}
