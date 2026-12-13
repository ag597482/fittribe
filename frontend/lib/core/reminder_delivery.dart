import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminders.dart';

/// Only generic reminder text enters Android's notification storage.
class ReminderDelivery {
  final plugin = FlutterLocalNotificationsPlugin();
  Future<void> _queue = Future.value();
  bool _initialized = false;
  String? status;
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _init() async {
    if (_initialized || !supported) return;
    tzdata.initializeTimeZones();
    await plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_notification'),
      ),
    );
    _initialized = true;
  }

  Future<bool> requestPermission() async {
    if (!supported) return false;
    await _init();
    return await plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()!
            .requestNotificationsPermission() ??
        false;
  }

  Future<void> replace(List<ReminderPlan> plans) {
    // Logout enqueues cancellation after every previous scheduling write.
    _queue = _queue.then((_) async {
      if (!supported) return;
      try {
        await _init();
        await plugin.cancelAll();
        final allowed =
            await plugin
                .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin
                >()!
                .areNotificationsEnabled() ??
            false;
        if (!allowed) {
          status = 'Allow notifications on this device to receive reminders.';
          return;
        }
        if (plans.length > 450) {
          status = 'Too many reminder times for this device. Reduce the number of enabled schedules.';
          return;
        }
        for (final plan in plans) {
          await plugin.zonedSchedule(
            id: plan.id,
            title: 'FitTribe reminder',
            body:
                'A habit reminder is due. Open FitTribe to view your routine.',
            scheduledDate: tz.TZDateTime.from(
              plan.at,
              tz.getLocation('Asia/Kolkata'),
            ),
            notificationDetails: const NotificationDetails(
              android: AndroidNotificationDetails(
                'habit_reminders',
                'Habit reminders',
                channelDescription:
                    'Your habit reminders scheduled in India Standard Time',
                importance: Importance.defaultImportance,
                visibility: NotificationVisibility.private,
              ),
            ),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            matchDateTimeComponents: plan.repeats
                ? DateTimeComponents.dayOfWeekAndTime
                : null,
          );
        }
        status = plans.isEmpty ? 'No reminders scheduled on this device.' : 'Reminders scheduled in IST. Android may delay delivery to save battery.';
      } catch (_) {
        status = 'Could not schedule reminders on this device. Open Reminders to retry.';
      }
    });
    return _queue;
  }
}
