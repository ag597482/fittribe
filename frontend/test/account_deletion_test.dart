import 'package:flutter/material.dart';
import 'package:in_health_frontend/core/ui.dart';
import 'package:in_health_frontend/features/delete_account_dialog.dart';
import 'package:in_health_frontend/features/privacy_policy.dart';

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

class FailingCleanupStore extends MemoryStore {
  String? failKey;
  @override
  Future<void> write(String key, String? value, {bool secret = true}) async {
    if (value == null && key == failKey) {
      throw StateError('Storage unavailable');
    }
    await super.write(key, value, secret: secret);
  }
}

void main() {
  ConnectedState make(
    MemoryStore store,
    Future<http.Response> Function(http.Request) handler,
  ) =>
      ConnectedState(
          store: store,
          api: HealthApi(
            DeviceConfig('https://test.example'),
            client: MockClient(handler),
          ),
        )
        ..loading = false
        ..signedIn = true
        ..principalId = 'owner'
        ..displayName = 'Asha'
        ..api.token = 'token';

  test(
    'fresh start clears deleted account credentials and cache on 401',
    () async {
      final store = MemoryStore();
      final s = ConnectedState(
        store: store,
        api: HealthApi(
          DeviceConfig('https://test.example'),
          client: MockClient((_) async => http.Response('{}', 401)),
        ),
      );
      final auth = s.authKey;
      final cache = 'fittribe.cache.${s.serverKey}.user.owner';
      await store.writeCredential(auth, jsonEncode({'principal': 'owner'}));
      await store.writeCredential('$auth.owner', 'revoked-token');
      await store.write(cache, 'private data');
      await s.initialize();
      expect(s.signedIn, isFalse);
      expect(s.busy, isFalse);
      expect(store.values[auth], isNull);
      expect(store.values['$auth.owner'], isNull);
      expect(store.values[cache], isNull);
      s.dispose();
    },
  );

  for (final failingPart in ['token', 'cache']) {
    test('confirmed deletion survives $failingPart cleanup failure', () async {
      final store = FailingCleanupStore();
      final s = make(store, (_) async => http.Response('', 204));
      final auth = s.authKey, cache = s.cacheKey;
      await store.writeCredential(auth, jsonEncode({'principal': 'owner'}));
      await store.writeCredential('$auth.owner', 'token');
      await store.write(cache, 'private data');
      store.failKey = failingPart == 'token' ? '$auth.owner' : cache;
      expect(await s.deleteAccount('current-password', 'DELETE'), isTrue);
      expect(s.signedIn, isFalse);
      expect(s.busy, isFalse);
      expect(s.api.token, isNull);
      expect(s.error, contains('account was deleted'));
      expect(s.error, contains('clear this app'));
      expect(store.values[auth], isNull);
      if (failingPart == 'token') expect(store.values[cache], isNull);
      if (failingPart == 'cache') expect(store.values['$auth.owner'], isNull);
      s.dispose();
    });
  }

  test('confirmed deletion clears credentials, cached data and session after server success', () async {
    final store = MemoryStore();
    final requests = <http.Request>[];
    final s = make(store, (r) async {
      requests.add(r);
      return http.Response('', 204);
    });
    await store.writeCredential(s.authKey, jsonEncode({'principal': 'owner'}));
    await store.writeCredential('${s.authKey}.owner', 'token');
    final cache = s.cacheKey;
    await store.write(cache, '{"private":true}');
    s.profile = {'display_name': 'Asha'};
    expect(await s.deleteAccount('current-password', 'DELETE'), isTrue);
    expect(requests.single.method, 'DELETE');
    expect(requests.single.url.path, '/api/v1/auth/account');
    expect(jsonDecode(requests.single.body), {
      'current_password': 'current-password',
      'confirmation': 'DELETE',
    });
    expect(s.signedIn, isFalse);
    expect(s.api.token, isNull);
    expect(s.profile, isEmpty);
    expect(s.route, 'login');
    expect(store.values[cache], isNull);
    expect(store.values.values.any((v) => v.contains('token')), isFalse);
    s.dispose();
  });
  test(
    'rejected deletion leaves local account and private cache intact',
    () async {
      final store = MemoryStore();
      final s = make(
        store,
        (_) async => http.Response(
          jsonEncode({
            'error': {
              'code': 'INVALID_PASSWORD',
              'message': 'Current password is incorrect',
            },
          }),
          403,
        ),
      );
      final cache = s.cacheKey;
      await store.write(cache, 'keep');
      expect(await s.deleteAccount('incorrect-password', 'DELETE'), isFalse);
      expect(s.signedIn, isTrue);
      expect(s.api.token, 'token');
      expect(store.values[cache], 'keep');
      expect(s.error, 'Current password is incorrect');
      s.dispose();
    },
  );
  test('missing typed confirmation never sends deletion', () async {
    var sent = false;
    final s = make(MemoryStore(), (_) async {
      sent = true;
      return http.Response('', 204);
    });
    expect(await s.deleteAccount('current-password', 'delete'), isFalse);
    expect(sent, isFalse);
    expect(s.signedIn, isTrue);
    s.dispose();
  });

  testWidgets(
    'deletion dialog requires password and exact confirmation, cancel sends nothing',
    (tester) async {
      var requests = 0;
      final s = make(MemoryStore(), (_) async {
        requests++;
        return http.Response('', 204);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: H.theme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<bool>(
                  context: context,
                  builder: (_) => DeleteAccountDialog(state: s),
                ),
                child: const Text('Open deletion'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open deletion'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Delete permanently'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Current password'),
        'password',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Type DELETE to confirm'),
        'delete',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Delete permanently'),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Type DELETE to confirm'),
        'DELETE',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Delete permanently'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(s.signedIn, isTrue);
      s.dispose();
    },
  );
  testWidgets('privacy content is available without authentication', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(theme: H.theme, home: const PrivacyPolicyPage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('FitTribe Privacy Policy'), findsOneWidget);
    expect(find.text('Who operates FitTribe'), findsOneWidget);
    expect(find.textContaining('contact.to.indra@gmail.com'), findsWidgets);
  });
}
