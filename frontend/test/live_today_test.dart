import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test(
    'Today persists check-ins and isolates account data on the local API',
    () async {
      final random = Random.secure();
      final password = List.generate(
        32,
        (_) => random.nextInt(36).toRadixString(36),
      ).join();
      final accounts = <ConnectedState>[];
      final clients = <ConnectedState>[];
      ConnectedState client() {
        final value = ConnectedState(
          store: MemoryStore(),
          api: HealthApi(DeviceConfig('http://127.0.0.1:18081')),
        )..loading = false;
        clients.add(value);
        return value;
      }

      addTearDown(() async {
        try {
          for (final account in accounts) {
            await account.api.send(
              'DELETE',
              '/auth/account',
              body: {'current_password': password, 'confirmation': 'DELETE'},
            );
          }
        } finally {
          for (final value in clients) {
            value.dispose();
          }
        }
      });
      Future<(ConnectedState, String)> signup() async {
        final phone =
            '9876${random.nextInt(1000000).toString().padLeft(6, '0')}';
        final user = client();
        expect(
          await user.authenticate(
            login: phone,
            password: password,
            name: 'Today acceptance',
          ),
          isTrue,
        );
        accounts.add(user);
        return (user, phone);
      }

      final (user, phone) = await signup();
      expect(user.today['date'], dateKey(istNow));
      expect(objects(user.today['habits']), isEmpty);
      for (final numeric in [false, true]) {
        expect(
          await user.saveHabitRow(
            null,
            name: numeric ? 'Water' : 'Walk',
            numeric: numeric,
            unit: numeric ? 'ml' : '',
            target: numeric ? 2000 : 1,
            weekdays: [0, 1, 2, 3, 4, 5, 6],
            reminder: false,
            time: '09:00:00',
          ),
          isTrue,
        );
      }
      final binary = user.habitRows.singleWhere((h) => h['kind'] == 'binary');
      final numeric = user.habitRows.singleWhere((h) => h['kind'] == 'count');
      expect(object(user.today['habit_totals']), {
        'completed': 0,
        'scheduled': 2,
      });
      expect(await user.logHabit(binary, 1), isTrue);
      expect(object(user.today['habit_totals'])['completed'], 1);
      expect(await user.logHabit(numeric, 1000), isTrue);
      expect(object(user.today['habit_totals'])['completed'], 1);
      expect(await user.logHabit(numeric, 2000), isTrue);
      expect(object(user.today['habit_totals'])['completed'], 2);
      final refreshed = client();
      expect(
        await refreshed.authenticate(login: phone, password: password),
        isTrue,
      );
      expect(object(refreshed.today['habit_totals'])['completed'], 2);
      final recent = object(refreshed.today['recent_progress']);
      expect(object(recent['habits'])['completed'], 2);
      expect(recent['active_days'], 1);
      expect(recent['from'], dateKey(istNow.subtract(const Duration(days: 6))));
      expect(recent['to'], dateKey(istNow.add(const Duration(days: 1))));
      expect(await refreshed.logHabit(binary, 0), isTrue);
      expect(object(refreshed.today['habit_totals'])['completed'], 1);
      final (other, _) = await signup();
      expect(objects(other.today['habits']), isEmpty);
      expect(
        object(object(other.today['recent_progress'])['habits'])['completed'],
        0,
      );
      stdout.writeln(
        'PASS: empty state, check-ins, numeric target, reload, undo, seven-day totals and account isolation',
      );
    },
    skip: Platform.environment['FITTRIBE_LIVE_TODAY'] != '1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
