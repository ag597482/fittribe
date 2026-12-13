// Calendar calculations deliberately ignore the device's timezone.
typedef ReminderRow = Map<String, dynamic>;
const _istOffset = Duration(hours: 5, minutes: 30);

class ReminderPlan {
  const ReminderPlan(this.id, this.at, this.repeats);
  final int id;
  final DateTime at;
  final bool repeats;
}

DateTime _local(DateTime instant) => instant.toUtc().add(_istOffset);
String _day(DateTime d) => d.toIso8601String().substring(0, 10);
int _stableID(String key) {
  var hash = 2166136261;
  for (final c in key.codeUnits) {
    hash = ((hash ^ c) * 16777619) & 0x7fffffff;
  }
  return hash;
}

List<ReminderPlan> reminderPlans(
  List<ReminderRow> habits,
  List<ReminderRow> reminders,
  DateTime now,
) {
  final localNow = _local(now), result = <ReminderPlan>[];
  final usedIDs = <int>{};
  for (final r in reminders) {
    if (r['enabled'] != true) continue;
    final h = habits.where((h) => h['id'] == r['habit_id']).firstOrNull;
    if (h == null) continue;
    final parts = (r['local_time'] as String)
        .split(':')
        .map(int.parse)
        .toList();
    for (final weekday in (h['weekdays'] as List).cast<int>().toSet()) {
      var at = DateTime.utc(
        localNow.year,
        localNow.month,
        localNow.day,
        parts[0],
        parts[1],
        parts.length > 2 ? parts[2] : 0,
      );
      at = at.add(Duration(days: (weekday - localNow.weekday % 7 + 7) % 7));
      if (!at.isAfter(localNow)) at = at.add(const Duration(days: 7));
      final start = h['start_date'] as String?;
      while (start != null && _day(at).compareTo(start) < 0) {
        at = at.add(const Duration(days: 7));
      }
      final archive = h['archived_from_date'] as String?;
      if (archive != null && _day(at).compareTo(archive) >= 0) continue;
      var id = _stableID('${r['id']}:$weekday');
      while (!usedIDs.add(id)) {
        id = (id + 1) & 0x7fffffff;
      }
      result.add(
        ReminderPlan(
          id,
          at.subtract(_istOffset),
          archive == null &&
              (start == null || start.compareTo(_day(localNow)) <= 0),
        ),
      );
    }
  }
  result.sort((a, b) => a.at.compareTo(b.at));
  return result;
}

List<ReminderRow> dueReminders(
  List<ReminderRow> habits,
  List<ReminderRow> reminders,
  List<ReminderRow> today,
  DateTime now,
) {
  final localNow = _local(now), date = _day(_local(now));
  return reminders.where((r) => r['enabled'] == true).expand((r) {
    final h = habits.where((h) => h['id'] == r['habit_id']).firstOrNull;
    if (h == null || !(h['weekdays'] as List).contains(localNow.weekday % 7)) {
      return <ReminderRow>[];
    }
    if ((h['start_date'] as String? ?? date).compareTo(date) > 0 ||
        (h['archived_from_date'] != null &&
            (h['archived_from_date'] as String).compareTo(date) <= 0)) {
      return <ReminderRow>[];
    }
    final logged = today.where((t) => t['id'] == h['id']).firstOrNull;
    if (logged?['completed'] == true) return <ReminderRow>[];
    final parts = (r['local_time'] as String)
        .split(':')
        .map(int.parse)
        .toList();
    final minute = parts[0] * 60 + parts[1];
    return localNow.hour * 60 + localNow.minute >= minute
        ? [h]
        : <ReminderRow>[];
  }).toList();
}
