import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test(
    'habit management persists edits, schedules, streaks and archive history',
    () async {
      final random = Random.secure();
      final password = List.generate(
        32,
        (_) => random.nextInt(36).toRadixString(36),
      ).join();
      final clients = <ConnectedState>[], accounts = <ConnectedState>[];
      ConnectedState client() {
        final s = ConnectedState(
          store: MemoryStore(),
          api: HealthApi(DeviceConfig('http://127.0.0.1:18081')),
        )..loading = false;
        clients.add(s);
        return s;
      }

      addTearDown(() async {
        try {
          for (final s in accounts) {
            await s.api.send(
              'DELETE',
              '/auth/account',
              body: {'current_password': password, 'confirmation': 'DELETE'},
            );
          }
        } finally {
          for (final s in clients) {
            s.dispose();
          }
        }
      });
      Future<(ConnectedState, String)> signup() async {
        final phone =
            '9876${random.nextInt(1000000).toString().padLeft(6, '0')}';
        final s = client();
        expect(
          await s.authenticate(
            login: phone,
            password: password,
            name: 'Habit QA',
          ),
          isTrue,
        );
        accounts.add(s);
        return (s, phone);
      }

      final (user, phone) = await signup();
      for (final numeric in [false, true]) {
        expect(
          await user.saveHabitRow(
            null,
            name: numeric ? 'Water' : 'Walk',
            numeric: numeric,
            unit: numeric ? 'ml' : '',
            target: numeric ? 2000 : 1,
            weekdays: [0, 1, 2, 3, 4, 5, 6],
            reminder: !numeric,
            time: '09:00:00',
          ),
          isTrue,
        );
      }
      Json row(String kind) =>
          user.habitRows.singleWhere((r) => r['kind'] == kind);
      expect(user.reminderRows, hasLength(1));
      expect(user.reminderRows.single['enabled'], isTrue);
      expect(await user.logHabit(row('binary'), 1), isTrue);
      expect(row('binary')['streak'], 1);
      expect(await user.logHabit(row('binary'), 0), isTrue);
      expect(row('binary')['streak'], 0);
      expect(await user.logHabit(row('binary'), 1), isTrue);
      expect(await user.logHabit(row('count'), 1000), isTrue);
      expect(row('count')['streak'], 0);
      expect(await user.logHabit(row('count'), 2000), isTrue);
      expect(row('count')['streak'], 1);
      final weekday = istNow.weekday - 1;
      Future<bool> editNumeric(List<int> days) => user.saveHabitRow(
        row('count'),
        name: 'Hydration',
        numeric: true,
        unit: 'ml',
        target: 3000,
        weekdays: days,
        reminder: false,
        time: '09:00:00',
      );
      expect(await editNumeric([weekday]), isTrue);
      expect(row('count')['streak'], 0);
      expect(await user.logHabit(row('count'), 3000), isTrue);
      expect(row('count')['streak'], 1);
      final numericId = row('count')['id'];
      expect(await editNumeric([(weekday + 1) % 7]), isTrue);
      expect(
        objects(user.today['habits']).any((r) => r['id'] == numericId),
        isFalse,
      );
      expect(await editNumeric([weekday]), isTrue);
      expect(
        objects(user.today['habits']).any((r) => r['id'] == numericId),
        isTrue,
      );
      expect(
        await user.saveHabitRow(
          row('binary'),
          name: 'Walk',
          numeric: false,
          unit: '',
          target: 1,
          weekdays: [0, 1, 2, 3, 4, 5, 6],
          reminder: false,
          time: '08:30:00',
        ),
        isTrue,
      );
      expect(user.reminderRows.single['enabled'], isFalse);
      expect(user.reminderRows.single['local_time'], startsWith('08:30'));
      final refreshed = client();
      expect(
        await refreshed.authenticate(login: phone, password: password),
        isTrue,
      );
      final saved = refreshed.habitRows.singleWhere(
        (r) => r['id'] == numericId,
      );
      expect(saved['name'], 'Hydration');
      expect(saved['target_value'], 3000);
      expect(saved['weekdays'], [(weekday + 1) % 7]);
      expect(saved['streak'], 1);
      expect(await user.archiveHabit(row('binary')), isTrue);
      final archived = row('binary');
      expect(
        archived['archived_from_date'],
        dateKey(istNow.add(const Duration(days: 1))),
      );
      expect(
        objects(user.today['habits']).any((r) => r['id'] == archived['id']),
        isTrue,
      );
      final logs = await user.api.all('/habits/${archived['id']}/logs');
      expect(logs.single['value'], 1);
      expect(await user.logHabit(archived, 0), isTrue);
      expect(await user.logHabit(archived, 1), isTrue);
      final (other, _) = await signup();
      await expectLater(
        other.api.send('GET', '/habits/$numericId'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
      expect(other.habitRows, isEmpty);
      stdout.writeln(
        'PASS: binary/numeric habits, reminder preference, schedule edits, target recalculation, streaks, persistence, archive history and account isolation',
      );
    },
    skip: Platform.environment['FITTRIBE_LIVE_HABITS'] != '1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
