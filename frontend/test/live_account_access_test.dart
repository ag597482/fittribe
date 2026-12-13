import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

// Explicitly opt in. The URL is fixed to the isolated FitTribe local API.
// This creates a disposable account and removes it at the end. Secrets stay in memory.
void main() {
  test(
    'FitTribe account lifecycle against real local API and PostgreSQL',
    () async {
      final random = Random.secure();
      final phone = '9876${random.nextInt(1000000).toString().padLeft(6, '0')}';
      final nonce = List.generate(
        18,
        (_) => random.nextInt(36).toRadixString(36),
      ).join();
      final initialPassword = 'Initial-$nonce';
      final changedPassword = 'Changed-$nonce';
      final temporaryPassword = 'Temporary-$nonce';
      final finalPassword = 'Final-$nonce';
      var activePassword = initialPassword;
      var created = false;
      final states = <ConnectedState>[];
      final clients = <HealthApi>[];
      HealthApi api() {
        final value = HealthApi(DeviceConfig('http://127.0.0.1:18081'));
        clients.add(value);
        return value;
      }

      ConnectedState state([MemoryStore? store]) {
        final value = ConnectedState(store: store ?? MemoryStore(), api: api())
          ..loading = false;
        states.add(value);
        return value;
      }

      final userStore = MemoryStore();
      final user = state(userStore);
      addTearDown(() async {
        try {
          if (created) {
            final cleanup = api();
            final result = await cleanup.send(
              'POST',
              '/auth/login',
              body: {'phone': '+91$phone', 'password': activePassword},
            );
            cleanup.token = result['token'] as String;
            await cleanup.send(
              'DELETE',
              '/auth/account',
              body: {
                'current_password': activePassword,
                'confirmation': 'DELETE',
              },
            );
          }
        } finally {
          for (final value in states) {
            value.dispose();
          }
          for (final value in clients) {
            value.client.close();
          }
        }
      });
      Future<void> rejects(Future<Object?> operation, int status) async {
        await expectLater(
          operation,
          throwsA(
            isA<ApiException>().having((e) => e.status, 'HTTP status', status),
          ),
        );
      }

      void passed(String label) => stdout.writeln('PASS: $label');

      await user.api.readiness();
      await rejects(
        api().send(
          'POST',
          '/auth/signup',
          body: {
            'phone': '+91123',
            'password': initialPassword,
            'display_name': 'Account QA',
          },
        ),
        422,
      );
      expect(
        await user.authenticate(
          login: phone,
          password: initialPassword,
          name: 'FitTribe account QA',
        ),
        isTrue,
      );
      created = true;
      final uid = user.principalId;
      expect(user.signedIn, isTrue);
      expect(user.displayName, 'FitTribe account QA');
      passed('signup with persisted identity; invalid mobile rejected');

      final duplicate = state();
      expect(
        await duplicate.authenticate(
          login: phone,
          password: initialPassword,
          name: 'Duplicate',
        ),
        isFalse,
      );
      expect(duplicate.signedIn, isFalse);
      final wrong = state();
      expect(
        await wrong.authenticate(login: phone, password: 'Wrong-$nonce'),
        isFalse,
      );
      expect(wrong.signedIn, isFalse);
      passed('duplicate account and wrong password rejected');

      final restored = state(userStore);
      await restored.initialize();
      expect(restored.signedIn, isTrue);
      expect(restored.principalId, uid);
      expect(
        await restored.run(() async {
          await restored.api.send(
            'PATCH',
            '/me',
            body: {'display_name': 'Updated FitTribe QA'},
          );
        }),
        isTrue,
      );
      expect(restored.displayName, 'Updated FitTribe QA');
      await rejects(
        restored.api.send('PATCH', '/me', body: {'display_name': '  '}),
        422,
      );
      await rejects(
        restored.api.send('GET', '/admin/users', query: {'phone': phone}),
        403,
      );
      passed('session restoration, profile update and admin isolation');

      final beforeChange = api()..token = restored.api.token;
      expect(
        await restored.changePassword('Wrong-$nonce', changedPassword),
        isFalse,
      );
      expect(
        await restored.changePassword(initialPassword, initialPassword),
        isFalse,
      );
      expect(
        await restored.changePassword(initialPassword, changedPassword),
        isTrue,
      );
      activePassword = changedPassword;
      await rejects(beforeChange.send('GET', '/me'), 401);
      expect(
        await wrong.authenticate(login: phone, password: initialPassword),
        isFalse,
      );
      passed(
        'password change rejects wrong/reused passwords and revokes old sessions',
      );

      expect(await restored.signOut(), isTrue);
      final afterLogout = state(userStore);
      await afterLogout.initialize();
      expect(afterLogout.signedIn, isFalse);
      expect(
        await afterLogout.authenticate(login: phone, password: changedPassword),
        isTrue,
      );
      expect(afterLogout.displayName, 'Updated FitTribe QA');
      passed('logout clears saved session; login restores saved profile');

      final administrator = state();
      final adminPassword = (await File(
        '../backend/data/admin-initial-password',
      ).readAsString()).trim();
      expect(
        await administrator.authenticate(
          login: 'admin',
          password: adminPassword,
          asAdmin: true,
        ),
        isTrue,
      );
      expect(await administrator.lookupUser(phone), isTrue);
      expect(administrator.foundUser?['id'], uid);
      expect(
        await administrator.userAction('password-reset', {
          'admin_password': 'Wrong-$nonce',
          'temporary_password': temporaryPassword,
          'expected_credential_version':
              administrator.foundUser!['credential_version'],
          'reason': 'Local FitTribe account acceptance test',
        }),
        isFalse,
      );
      expect(
        await administrator.userAction('password-reset', {
          'admin_password': adminPassword,
          'temporary_password': temporaryPassword,
          'expected_credential_version':
              administrator.foundUser!['credential_version'],
          'reason': 'Local FitTribe account acceptance test',
        }),
        isTrue,
      );
      activePassword = temporaryPassword;
      await rejects(afterLogout.api.send('GET', '/me'), 401);
      passed(
        'admin reauthentication required; reset revokes previous sessions',
      );

      final resetUser = state();
      expect(
        await resetUser.authenticate(login: phone, password: temporaryPassword),
        isTrue,
      );
      expect(resetUser.requiresPasswordChange, isTrue);
      expect(resetUser.route, 'temporary');
      await rejects(resetUser.api.send('GET', '/me'), 403);
      expect(
        await resetUser.changePassword(temporaryPassword, temporaryPassword),
        isFalse,
      );
      expect(resetUser.requiresPasswordChange, isTrue);
      expect(
        await resetUser.changePassword(temporaryPassword, finalPassword),
        isTrue,
      );
      activePassword = finalPassword;
      expect(resetUser.requiresPasswordChange, isFalse);
      expect(resetUser.route, 'today');
      passed(
        'temporary credentials restricted until a different password is chosen',
      );

      final secondDevice = state();
      expect(
        await secondDevice.authenticate(login: phone, password: finalPassword),
        isTrue,
      );
      expect(await resetUser.signOut(everywhere: true), isTrue);
      await rejects(secondDevice.api.send('GET', '/me'), 401);
      passed('log out everywhere revokes another device');
    },
    skip: Platform.environment['FITTRIBE_LIVE_ACCOUNTS'] != '1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
