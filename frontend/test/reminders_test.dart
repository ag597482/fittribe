import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/reminders.dart';

void main() {
  final habits = <Map<String, dynamic>>[
    {
      'id': 'h',
      'name': 'Walk',
      'weekdays': [0, 1],
      'start_date': '2026-11-01',
    },
  ];
  final reminders = <Map<String, dynamic>>[
    {'id': 'r', 'habit_id': 'h', 'local_time': '09:00:00', 'enabled': true},
  ];
  test('scheduled instants use IST and Sunday zero weekdays', () {
    final plans = reminderPlans(
      habits,
      reminders,
      DateTime.utc(2026, 11, 7, 20),
    );
    expect(plans.length, 2);
    expect(plans.first.at.toUtc(), DateTime.utc(2026, 11, 8, 3, 30));
    expect(plans.last.at.toUtc(), DateTime.utc(2026, 11, 9, 3, 30));
    expect(plans.every((p) => p.repeats), true);
    expect(plans.map((p) => p.id).toSet().length, 2);
  });
  test('archive cutoff is exclusive and disables repeat', () {
    final plans = reminderPlans(
      [
        {...habits.single, 'archived_from_date': '2026-11-09'},
      ],
      reminders,
      DateTime.utc(2026, 11, 7, 20),
    );
    expect(plans.length, 1);
    expect(plans.single.repeats, false);
  });
  test('disabled reminder is absent and overdue time advances a week', () {
    expect(
      reminderPlans(habits, [
        {...reminders.single, 'enabled': false},
      ], DateTime.utc(2026)),
      isEmpty,
    );
    final plans = reminderPlans(
      habits,
      reminders,
      DateTime.utc(2026, 11, 8, 4),
    );
    expect(plans.first.at.toUtc(), DateTime.utc(2026, 11, 9, 3, 30));
    expect(plans.last.at.toUtc(), DateTime.utc(2026, 11, 15, 3, 30));
  });
  test('due cards only include enabled, incomplete scheduled habits today', () {
    final due = dueReminders(habits, reminders, [
      {...habits.single, 'completed': false},
    ], DateTime.utc(2026, 11, 8, 4));
    expect(due.single['name'], 'Walk');
    expect(
      dueReminders(habits, reminders, [
        {...habits.single, 'completed': true},
      ], DateTime.utc(2026, 11, 8, 4)),
      isEmpty,
    );
    expect(
      dueReminders(habits, reminders, habits, DateTime.utc(2026, 11, 10, 4)),
      isEmpty,
    );
  });
}
