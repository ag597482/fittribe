import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/reminder_delivery.dart';
import 'package:in_health_frontend/core/reminders.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('future start reaches Android as bounded one-shot instead of weekday matching', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return {'initialize', 'areNotificationsEnabled'}.contains(call.method)
              ? true
              : null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final plans = reminderPlans(
      [
        {
          'id': 'h',
          'weekdays': [0],
          'start_date': '2099-11-22',
        },
      ],
      [
        {'id': 'r', 'habit_id': 'h', 'enabled': true, 'local_time': '09:00:00'},
      ],
      DateTime.now(),
    );
    await ReminderDelivery().replace(plans);
    final scheduled = calls.singleWhere((c) => c.method == 'zonedSchedule');
    expect(scheduled.arguments['scheduledDateTime'], startsWith('2099-11-22'));
    expect(scheduled.arguments.containsKey('matchDateTimeComponents'), false);
    expect(calls.firstWhere((c) => c.method == 'cancelAll'), isNotNull);
  });
}
