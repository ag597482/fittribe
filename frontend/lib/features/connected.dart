import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/connected_state.dart';
import '../core/reminder_coordinator.dart';
import '../core/reminders.dart';
import '../core/state.dart';
import '../core/ui.dart';
import 'device_settings.dart';
import 'exercise_artwork.dart';
import 'exercise_chart.dart';
import 'privacy_policy.dart';
import 'delete_account_dialog.dart';
import 'invite_peer_dialog.dart';

class ConnectedScreen extends StatefulWidget {
  const ConnectedScreen({super.key, required this.state, this.reminders});
  final ConnectedState state;
  final ReminderCoordinator? reminders;
  @override
  State<ConnectedScreen> createState() => _ConnectedScreenState();
}

class _ConnectedScreenState extends State<ConnectedScreen> {
  ConnectedState get s => widget.state;
  String query = '',
      difficulty = 'All',
      equipment = 'All',
      muscle = 'All',
      statusFilter = 'All';
  Json? exerciseStats;
  final lookup = TextEditingController();
  @override
  void dispose() {
    lookup.dispose();
    super.dispose();
  }

  Widget action(
    String label,
    VoidCallback onTap, {
    IconData? icon,
    bool secondary = false,
  }) => ActionButton(
    label,
    onPressed: s.busy ? null : onTap,
    icon: icon,
    secondary: secondary,
  );
  Widget block(List<Widget> children) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap(children),
    ),
  );
  Widget row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: H.muted)),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
  Widget title(String value, {String? subtitle}) =>
      Heading(value, subtitle: subtitle);
  Widget empty(String text) => Note(text, icon: Icons.spa_outlined);
  String rate(dynamic v) =>
      v is num ? '${(v * 100).toStringAsFixed(0)}%' : 'No scheduled habits';
  Future<void> refresh() async {
    await s.run(s.refresh, reload: false);
  }

  Future<Map<String, String>?> form(
    String title,
    Map<String, String> initial, {
    Set<String> secret = const {},
    Set<String> multiline = const {},
    String submit = 'Save',
  }) async {
    final controllers = initial.map(
      (k, v) => MapEntry(k, TextEditingController(text: v)),
    );
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title, style: H.serif(24)),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: gap([
                for (final e in controllers.entries)
                  TextField(
                    controller: e.value,
                    obscureText: secret.contains(e.key),
                    autocorrect: !secret.contains(e.key),
                    enableSuggestions: !secret.contains(e.key),
                    maxLines: multiline.contains(e.key) ? 4 : 1,
                    decoration: InputDecoration(labelText: e.key),
                  ),
              ]),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              c,
              controllers.map((k, v) => MapEntry(k, v.text)),
            ),
            child: Text(submit),
          ),
        ],
      ),
    );
    // Dialog routes finish their exit animation before disposing editable text.
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      for (final c in controllers.values) {
        c.dispose();
      }
    });
    return result;
  }

  Future<void> editHabit([Json? h]) async {
    final reminder = s.reminderRows
        .where((r) => r['habit_id'] == h?['id'])
        .firstOrNull;
    final name = TextEditingController(text: h?['name'] as String? ?? '');
    final target = TextEditingController(text: '${h?['target_value'] ?? 1}');
    final unit = TextEditingController(text: h?['unit'] as String? ?? '');
    var numeric = h?['kind'] == 'count', enabled = reminder?['enabled'] == true;
    final days =
        ((h?['weekdays'] as List?)?.map((v) => ((v as int) + 6) % 7).toSet() ??
        {0, 1, 2, 3, 4, 5, 6});
    var time = reminder?['local_time']?.toString() ?? '08:00:00';
    String? validation;
    final values = await showDialog<Json>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(
            h == null ? 'Create a habit' : 'Edit habit',
            style: H.serif(24),
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: gap([
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Habit name'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Track a number'),
                    value: numeric,
                    onChanged: h == null
                        ? (v) => update(() => numeric = v)
                        : null,
                  ),
                  if (numeric) ...[
                    TextField(
                      controller: target,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Daily target',
                      ),
                    ),
                    TextField(
                      controller: unit,
                      readOnly: h != null,
                      decoration: const InputDecoration(
                        labelText: 'Unit (mL, steps…)',
                      ),
                    ),
                  ],
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Repeat on · IST'),
                  ),
                  if (h != null)
                    const Text(
                      'Type and unit stay fixed. Changing the target or weekdays also recalculates past completion and streaks.',
                    ),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (var i = 0; i < 7; i++)
                        FilterChip(
                          label: Text(
                            [
                              'Mon',
                              'Tue',
                              'Wed',
                              'Thu',
                              'Fri',
                              'Sat',
                              'Sun',
                            ][i],
                          ),
                          selected: days.contains(i),
                          onSelected: (v) => update(() {
                            v ? days.add(i) : days.remove(i);
                          }),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Reminder preference'),
                    subtitle: const Text(
                      'Uses IST. Enable device notifications in Reminders on Android.',
                    ),
                    value: enabled,
                    onChanged: (v) => update(() => enabled = v),
                  ),
                  if (enabled)
                    TextButton(
                      onPressed: () async {
                        final parts = time.split(':');
                        final picked = await showTimePicker(
                          context: c,
                          initialTime: TimeOfDay(
                            hour: int.parse(parts[0]),
                            minute: int.parse(parts[1]),
                          ),
                        );
                        if (picked != null) {
                          update(
                            () => time =
                                '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00',
                          );
                        }
                      },
                      child: Text('Reminder at ${time.substring(0, 5)} IST'),
                    ),
                  if (validation != null)
                    Text(
                      validation!,
                      style: const TextStyle(color: Colors.red),
                    ),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(target.text);
                if (name.text.trim().isEmpty ||
                    utf8.encode(name.text.trim()).length > 150 ||
                    utf8.encode(unit.text.trim()).length > 40 ||
                    days.isEmpty ||
                    (numeric &&
                        (value == null ||
                            !value.isFinite ||
                            value <= 0 ||
                            value > 999999999))) {
                  update(
                    () => validation = 'Use a short name and unit, a finite target between 0 and 999999999 (above zero), and at least one day.',
                  );
                  return;
                }
                Navigator.pop(c, {
                  'name': name.text.trim(),
                  'numeric': numeric,
                  'target': numeric ? value : 1.0,
                  'unit': unit.text.trim(),
                  'days': days.toList()..sort(),
                  'enabled': enabled,
                  'time': time,
                });
              },
              child: const Text('Save habit'),
            ),
          ],
        ),
      ),
    );
    if (values != null) {
      await s.saveHabitRow(
        h,
        name: values['name'] as String,
        numeric: values['numeric'] as bool,
        unit: values['unit'] as String,
        target: values['target'] as double,
        weekdays: (values['days'] as List).cast<int>(),
        reminder: values['enabled'] as bool,
        time: values['time'] as String,
      );
    }
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      name.dispose();
      target.dispose();
      unit.dispose();
    });
  }

  Future<void> log(Json h) async {
    if (h['kind'] == 'binary') {
      await s.logHabit(h, h['completed'] == true ? 0 : 1);
      return;
    }
    final v = await form('Log ${h['name']}', {
      'Daily total (${h['unit']})': '${h['logged_value'] ?? 0}',
    });
    if (v == null) return;
    final value = double.tryParse(v.values.single);
    if (value == null || !value.isFinite || value < 0 || value > 999999999) {
      s.error = 'Enter a finite total between 0 and 999999999.';
      s.notifyListeners();
      return;
    }
    await s.logHabit(h, value);
  }

  Widget habitTile(Json h) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: IconButton(
      tooltip: h['kind'] == 'count'
          ? 'Log ${h['name']}'
          : h['completed'] == true
          ? 'Undo ${h['name']}'
          : 'Complete ${h['name']}',
      onPressed: s.busy ? null : () => log(h),
      icon: Icon(
        h['completed'] == true
            ? Icons.check_circle
            : h['kind'] == 'count'
            ? Icons.add_circle_outline
            : Icons.radio_button_unchecked,
        color: H.green,
      ),
    ),
    title: Text('${h['name']}'),
    subtitle: Text(
      h['kind'] == 'count'
          ? '${h['logged_value'] ?? 0} / ${h['target_value']} ${h['unit']}'
          : h['completed'] == true
          ? 'Completed today'
          : 'Ready when you are',
    ),
    trailing: IconButton(
      tooltip: 'Habit details',
      onPressed: () {
        s.selectedRow =
            s.habitRows.where((r) => r['id'] == h['id']).firstOrNull ?? h;
        s.go('habit-detail');
      },
      icon: const Icon(Icons.chevron_right),
    ),
  );
  Widget metrics(Json data) {
    final habits = object(data['habits']), workouts = object(data['workouts']);
    return block([
      row('Habit completion', rate(habits['completion_rate'])),
      row(
        'Scheduled habits completed',
        '${habits['completed'] ?? 0} / ${habits['scheduled'] ?? 0}',
      ),
      row('Completed workouts', '${workouts['completed'] ?? 0}'),
      row(
        'Workout minutes',
        '${((workouts['duration_seconds'] as num? ?? 0) / 60).round()}',
      ),
      row('Active days', '${data['active_days'] ?? 0}'),
    ]);
  }

  Widget weekPicker() => Row(
    children: [
      IconButton(
        tooltip: 'Previous week',
        onPressed:
            s.busy ||
                s.weekStart.isBefore(monday.subtract(const Duration(days: 350)))
            ? null
            : () {
                s.weekStart = s.weekStart.subtract(const Duration(days: 7));
                refresh();
              },
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(child: Text(s.weekLabel, textAlign: TextAlign.center)),
      IconButton(
        tooltip: 'Next week',
        onPressed: s.busy || !s.weekStart.isBefore(monday)
            ? null
            : () {
                s.weekStart = s.weekStart.add(const Duration(days: 7));
                refresh();
              },
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
  List<Widget> today() {
    final date = s.today['date']?.toString();
    if (date != dateKey(istNow)) {
      return [
        title('A little better, every day.'),
        empty(
          date == null
              ? 'Today is unavailable. Refresh to try again.'
              : 'Last loaded: $date · IST. Refresh to load today’s habits and progress.',
        ),
        action('Refresh Today', refresh, icon: Icons.refresh),
      ];
    }
    final recent = object(s.today['recent_progress']);
    final end = DateTime.tryParse(recent['to']?.toString() ?? '');
    return [
      title(
        'A little better, every day.',
        subtitle:
            'Welcome${s.displayName.isEmpty ? '' : ', ${s.displayName}'} · ${dateKey(istNow)} · IST',
      ),
      if (s.profile['notification_enabled'] == true)
        for (final habit in dueReminders(
          s.habitRows,
          s.reminderRows,
          dateKey(istNow) == s.today['date'] ? objects(s.today['habits']) : [],
          DateTime.now(),
        ))
          ListTile(
            leading: const Icon(Icons.notifications_active_outlined),
            title: Text('Reminder: ${habit['name']}'),
            subtitle: const Text('Due today · IST'),
            trailing: TextButton(
              onPressed: s.busy ? null : () => log(habit),
              child: const Text('Log habit'),
            ),
          ),
      block([
        Row(
          children: [
            Expanded(child: Text('Today’s habits', style: H.serif(23))),
            Text(
              '${object(s.today['habit_totals'])['completed'] ?? 0} / ${object(s.today['habit_totals'])['scheduled'] ?? 0}',
              style: const TextStyle(color: H.green),
            ),
          ],
        ),
        if (objects(s.today['habits']).isEmpty)
          empty('No habits scheduled today. Add a habit to start your rhythm.'),
        ...objects(s.today['habits']).map(habitTile),
        action(
          'Create a habit',
          () => editHabit(),
          icon: Icons.add,
          secondary: true,
        ),
      ]),
      block([
        title(
          'Make room for movement',
          subtitle:
              'Log the sets you complete. Save when your workout is finished.',
        ),
        row(
          'Completed today',
          '${object(s.today['workouts'])['completed'] ?? 0} workouts',
        ),
        if (s.draftSets.isNotEmpty)
          const Note('You have an unsent workout draft on this device.'),
        if (s.catalog.isEmpty && s.draftSets.isEmpty)
          empty(
            'No exercises are available yet. Your administrator can publish the exercise library.',
          )
        else
          action(
            s.draftSets.isEmpty ? 'Start workout' : 'Continue workout',
            s.beginWorkout,
            icon: Icons.fitness_center,
          ),
        action('Browse exercises', () => s.go('exercises'), secondary: true),
      ]),
      title(
        'Last 7 days',
        subtitle: end == null
            ? null
            : '${recent['from']} – ${dateKey(end.subtract(const Duration(days: 1)))} · IST',
      ),
      if (recent.isEmpty)
        empty('Recent progress is unavailable. Refresh to try again.')
      else
        metrics(recent),
      action('Your weekly progress', () => s.go('progress'), secondary: true),
    ];
  }

  List<Widget> habits() {
    final rows = s.habitRows
        .where(
          (h) => statusFilter == 'Archived'
              ? h['archived_from_date'] != null
              : h['archived_from_date'] == null,
        )
        .toList();
    return [
      title(
        'Small habits, lasting change',
        subtitle: 'Your routine, one day at a time.',
      ),
      Wrap(
        spacing: 10,
        children: ['Active', 'Archived']
            .map(
              (v) => ChoiceChip(
                label: Text(v),
                selected:
                    (statusFilter == 'All' ? 'Active' : statusFilter) == v,
                onSelected: (_) => setState(() => statusFilter = v),
              ),
            )
            .toList(),
      ),
      action('Create habit', () => editHabit(), icon: Icons.add),
      if (rows.isEmpty)
        empty(
          'No ${statusFilter == 'Archived' ? 'archived' : 'active'} habits yet.',
        ),
      ...rows.map(
        (h) => block([
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${h['name']}', style: H.serif(22)),
            subtitle: Text(
              '${h['kind'] == 'count' ? '${h['target_value']} ${h['unit']}' : 'Daily check-in'} · ${weekdays(h)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              s.selectedRow = h;
              s.go('habit-detail');
            },
          ),
          Text(
            'Streak: ${habitStreak(h)}',
            style: const TextStyle(color: H.green),
          ),
        ]),
      ),
    ];
  }

  String weekdays(Json h) => (h['weekdays'] as List? ?? [])
      .map((d) => ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'][d as int])
      .join(', ');
  String habitStreak(Json h) {
    final count = h['streak'] ?? 0;
    return '$count scheduled ${count == 1 ? 'day' : 'days'}';
  }

  List<Widget> habitDetail() {
    final selected = s.selectedRow;
    if (selected == null) return [empty('Select a habit first.')];
    final refreshed = s.habitRows
        .where((r) => r['id'] == selected['id'])
        .firstOrNull;
    // A save can be acknowledged before a following reminder/refresh request fails.
    // Prefer fresh rows, but never replace that acknowledged newer version.
    final h =
        refreshed != null &&
            (refreshed['version'] as num? ?? 0) >=
                (selected['version'] as num? ?? 0)
        ? refreshed
        : selected;
    final freshToday = s.today['date'] == dateKey(istNow);
    final current = freshToday
        ? objects(s.today['habits'])
              .where((r) => r['id'] == h['id'])
              .firstOrNull
        : null;
    return [
      title('${h['name']}', subtitle: '${weekdays(h)} · IST'),
      block([
        row(
          'Daily target',
          h['kind'] == 'count'
              ? '${h['target_value']} ${h['unit']}'
              : 'Complete once',
        ),
        row('Started', '${h['start_date']}'),
        row('Streak', habitStreak(h)),
        const Text(
          'Consecutive scheduled days. Rest days do not break the streak; today stays open until midnight IST.',
        ),
        if (h['archived_from_date'] != null)
          row('Archived from', '${h['archived_from_date']}'),
      ]),
      if (current != null)
        action(
          h['kind'] == 'binary' && current['completed'] == true
              ? 'Undo today'
              : 'Log today',
          () => log(current),
        )
      else
        empty(
          freshToday ? 'Not scheduled today.' : 'Refresh before logging today.',
        ),
      if (h['archived_from_date'] == null) ...[
        action('Edit habit & reminder', () => editHabit(h), secondary: true),
        TextButton(
          onPressed: s.busy
              ? null
              : () async {
                  if (await confirm(
                    context,
                    'Archive habit?',
                    'It will leave your schedule from the next IST date. Existing logs stay in your history.',
                    action: 'Archive',
                  )) {
                    await s.archiveHabit(h);
                  }
                },
          child: const Text('Archive habit'),
        ),
      ],
      action('View logged totals', () async {
        await s.run(() async {
          final logs = await s.api.all('/habits/${h['id']}/logs');
          logs.sort(
            (a, b) => '${b['local_date']}'.compareTo('${a['local_date']}'),
          );
          if (mounted) {
            await showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Logged totals · last 30 days'),
                content: SizedBox(
                  width: 450,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: logs.isEmpty
                          ? [const Text('No logs yet.')]
                          : logs
                                .map(
                                  (l) => row(
                                    '${l['local_date']}',
                                    '${l['value']} ${h['unit']}',
                                  ),
                                )
                                .toList(),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Close'),
                  ),
                ],
              ),
            );
          }
        }, reload: false);
      }, secondary: true),
    ];
  }

  Widget filter(
    String label,
    List<String> values,
    String value,
    ValueChanged<String> update,
  ) => SizedBox(
    width: 180,
    child: DropdownButtonFormField<String>(
      initialValue: values.contains(value) ? value : 'All',
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: values
          .map(
            (v) => DropdownMenuItem(
              value: v,
              child: Text(titleCase(v), overflow: TextOverflow.ellipsis),
            ),
          )
          .toList(),
      onChanged: (v) => setState(() => update(v!)),
    ),
  );
  List<Widget> catalog({bool admin = false}) {
    final all = admin ? s.adminRows : s.catalog;
    final rows =
        all
            .where(
              (e) =>
                  '${e['name']}'.toLowerCase().contains(query.toLowerCase()) &&
                  (difficulty == 'All' || e['difficulty'] == difficulty) &&
                  (equipment == 'All' ||
                      (e['equipment_codes'] as List? ?? []).contains(
                        equipment,
                      )) &&
                  (muscle == 'All' ||
                      (e['muscle_codes'] as List? ?? []).contains(muscle)) &&
                  (!admin ||
                      statusFilter == 'All' ||
                      e['status'] == statusFilter),
            )
            .toList()
          ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    final equipmentValues =
        all
            .expand((e) => (e['equipment_codes'] as List? ?? []).cast<String>())
            .toSet()
            .toList()
          ..sort();
    final muscleValues =
        all
            .expand((e) => (e['muscle_codes'] as List? ?? []).cast<String>())
            .toSet()
            .toList()
          ..sort();
    return [
      title(
        admin ? 'Exercise catalog' : 'Find your movement',
        subtitle: admin
            ? 'Create, review and publish your exercise library.'
            : 'Choose an exercise and build a routine that feels right.',
      ),
      if (admin) action('New exercise', () => editExercise(), icon: Icons.add),
      TextField(
        onChanged: (v) => setState(() => query = v),
        decoration: const InputDecoration(
          hintText: 'Search exercises',
          prefixIcon: Icon(Icons.search),
        ),
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          filter(
            'Difficulty',
            ['All', 'beginner', 'intermediate', 'advanced'],
            difficulty,
            (v) => difficulty = v,
          ),
          filter(
            'Equipment',
            ['All', ...equipmentValues],
            equipment,
            (v) => equipment = v,
          ),
          filter('Muscle', ['All', ...muscleValues], muscle, (v) => muscle = v),
          if (admin)
            filter(
              'Status',
              ['All', 'draft', 'published', 'archived'],
              statusFilter,
              (v) => statusFilter = v,
            ),
        ],
      ),
      if (rows.isEmpty)
        empty(
          admin
              ? 'No exercises yet. Create your first draft.'
              : 'No published exercises match your filters.',
        ),
      Text(
        '${rows.length} ${rows.length == 1 ? 'exercise' : 'exercises'}',
        style: const TextStyle(color: H.muted),
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 1100
              ? 3
              : constraints.maxWidth >= 680
              ? 2
              : 1;
          final width = (constraints.maxWidth - (columns - 1) * 20) / columns;
          return Wrap(
            spacing: 20,
            runSpacing: 20,
            children: rows
                .map(
                  (e) => SizedBox(
                    width: width,
                    child: block([
                      if (e['illustration_key'] != null)
                        ExerciseArtwork(
                          artworkKey: '${e['illustration_key']}',
                          name: '${e['name']}',
                        )
                      else if (s.extendedFeatures && e['media_url'] != null)
                        media('${e['media_url']}'),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${e['name']}', style: H.serif(23)),
                        subtitle: Text(
                          '${titleCase('${e['difficulty']}')} · ${titleCase('${e['tracking_type']}')}${admin ? ' · ${titleCase('${e['status']}')}' : ''}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          s.selectedRow = e;
                          s.go(admin ? 'admin-editor' : 'exercise-detail');
                        },
                      ),
                    ]),
                  ),
                )
                .toList(),
          );
        },
      ),
    ];
  }

  Widget media(String url) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Image.network(
      s.api.mediaUrl(url),
      height: 220,
      width: double.infinity,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Note(
        'Image link expired or unavailable. Refresh to request a new link.',
      ),
    ),
  );
  List<Widget> exerciseDetail() {
    final selectedRow = s.selectedRow;
    if (selectedRow == null) return [empty('Select an exercise first.')];
    final e =
        s.catalog.where((r) => r['id'] == selectedRow['id']).firstOrNull ??
        selectedRow;
    final selected = s.trackedRows.any((r) => r['exercise_id'] == e['id']);
    return [
      title(
        '${e['name']}',
        subtitle:
            '${titleCase('${e['difficulty']}')} · ${titleCase('${e['tracking_type']}')}',
      ),
      if (e['illustration_key'] != null)
        ExerciseArtwork(
          artworkKey: '${e['illustration_key']}',
          name: '${e['name']}',
        )
      else if (s.extendedFeatures && e['media_url'] != null)
        media('${e['media_url']}'),
      block([
        Text('How to move', style: H.serif(23)),
        Text('${e['instructions'] ?? ''}', style: const TextStyle(height: 1.6)),
        row('Muscles', (e['muscle_codes'] as List? ?? []).join(', ')),
        row('Equipment', (e['equipment_codes'] as List? ?? []).join(', ')),
        if ((e['equipment_codes'] as List? ?? []).contains('dumbbells'))
          const Note(
            'For dumbbell exercises, record the weight of one dumbbell consistently.',
          ),
      ]),
      SwitchListTile(
        title: const Text('Track this exercise'),
        subtitle: const Text(
          'Include its progress in your requested summaries.',
        ),
        value: selected,
        onChanged: s.busy ? null : (v) => s.track(e, v),
      ),
      action(s.draftSets.isEmpty ? 'Start workout' : 'Add to workout', () {
        if (s.draftSets.isEmpty) {
          s.beginWorkout('${e['id']}');
        } else {
          s.draftSets.add(WorkoutSet('${e['id']}'));
          s.go('workout');
          s.changed();
        }
      }, icon: Icons.fitness_center),
    ];
  }

  Future<void> chooseExercise() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add an exercise'),
        content: SizedBox(
          width: 450,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.catalog.isEmpty)
                  const Text('No published exercises available.'),
                ...s.catalog.map(
                  (e) => ListTile(
                    title: Text('${e['name']}'),
                    onTap: () => Navigator.pop(c, '${e['id']}'),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (picked != null) {
      s.draftSets.add(WorkoutSet(picked));
      s.changed();
    }
  }

  List<Widget> workout() => [
    title(
      'Your workout',
      subtitle: 'Move at your own pace. Record each set when you finish.',
    ),
    const Note(
      'Unsent draft · Only a successfully saved, completed workout counts toward progress.',
    ),
    if (kIsWeb)
      const Note(
        'Keep this tab open until you save. Reloading or closing the browser clears an unsent draft.',
      ),
    if (s.draftFinished != null)
      const Note(
        'Save is awaiting confirmation. Retry uses the same workout and finish time. Sets are locked until this attempt is resolved.',
      ),
    for (final id in s.draftSets.map((v) => v.exerciseId).toSet())
      block([
        Text('${s.exercise(id)['name']}', style: H.serif(23)),
        for (final entry in s.draftSets.indexed.where(
          (v) => v.$2.exerciseId == id,
        ))
          setEditor(entry.$1, entry.$2),
        if (s.draftFinished == null)
          action(
            'Add set',
            () {
              s.draftSets.add(WorkoutSet(id));
              s.changed();
            },
            icon: Icons.add,
            secondary: true,
          ),
      ]),
    if (s.draftFinished == null)
      action('Add exercise', chooseExercise, icon: Icons.add, secondary: true),
    action(
      s.draftFinished == null
          ? 'Finish and save workout'
          : 'Retry saving workout',
      () => s.completeWorkout(),
      icon: Icons.check,
    ),
    TextButton(
      onPressed: s.busy
          ? null
          : () async {
              if (await confirm(
                context,
                'Discard workout?',
                'The unsent sets will be removed.',
                action: 'Discard',
              )) {
                await s.discardDraft();
              }
            },
      child: const Text('Discard workout'),
    ),
  ];
  Widget setEditor(int index, WorkoutSet set) {
    final type = s.exercise(set.exerciseId)['tracking_type'];
    final locked = s.busy || s.draftFinished != null;
    Widget number(String label, String value, void Function(String) change) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: TextFormField(
              key: ValueKey('$index:$label'),
              initialValue: value,
              enabled: !locked,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: label),
              onChanged: (v) {
                change(v);
                s.changed();
              },
            ),
          ),
        );
    return Row(
      children: [
        SizedBox(width: 30, child: Text('${index + 1}')),
        if (type == 'duration')
          number(
            'Seconds',
            '${set.seconds}',
            (v) => set.seconds = int.tryParse(v) ?? 0,
          )
        else ...[
          if (type != 'reps_only')
            number(
              'kg',
              '${set.load}',
              (v) => set.load = double.tryParse(v) ?? 0,
            ),
          number('Reps', '${set.reps}', (v) => set.reps = int.tryParse(v) ?? 0),
        ],
        Checkbox(
          semanticLabel: 'Set ${index + 1} completed',
          value: set.completed,
          onChanged: locked
              ? null
              : (v) {
                  set.completed = v!;
                  s.changed();
                },
        ),
        IconButton(
          tooltip: 'Remove set',
          onPressed: locked
              ? null
              : () {
                  s.draftSets.removeAt(index);
                  s.changed();
                },
          icon: const Icon(Icons.close, size: 18),
        ),
      ],
    );
  }

  List<Widget> workoutDetail() {
    final w = s.selectedRow ?? {};
    return [
      title(
        'Workout saved',
        subtitle: 'Your completed movement is part of your progress.',
      ),
      block([
        row('Completed', istDisplay(w['finished_at'])),
        row(
          'Duration',
          '${((w['duration_seconds'] as num? ?? 0) / 60).round()} minutes',
        ),
        for (final e in objects(w['exercises'])) ...[
          Text('${e['name_snapshot']}', style: H.serif(21)),
          for (final set in objects(e['sets']))
            row(
              'Set ${set['set_number']}',
              set['duration_seconds'] != null
                  ? '${set['duration_seconds']} seconds'
                  : '${set['reps']} reps${set['load_kg'] != null ? ' × ${set['load_kg']} kg' : ''}',
            ),
        ],
      ]),
      action('Back to Today', () => s.go('today')),
    ];
  }

  List<Widget> progress() => [
    title(
      'Your progress',
      subtitle: 'Every completed habit and workout adds up.',
    ),
    weekPicker(),
    metrics(s.aggregate),
    action(
      'Generate a weekly summary',
      () => s.previewSummary(),
      icon: Icons.auto_awesome,
    ),
    action('Saved summaries', () => s.go('saved-summaries'), secondary: true),
    title('Tracked exercises'),
    if (s.trackedRows.isEmpty)
      empty('Choose exercises to track their progress.'),
    ...s.trackedRows.map(
      (e) => block([
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('${e['name']}'),
          subtitle: Text(
            '${titleCase('${e['tracking_type']}')} · ${titleCase('${e['status']}')}',
          ),
          trailing: const Icon(Icons.insights_outlined),
          onTap: () async {
            await s.run(() async {
              final data = await s.api.send(
                'GET',
                '/progress/exercises/${e['exercise_id']}',
                query: {
                  'from': dateKey(istNow.subtract(const Duration(days: 90))),
                  'to': dateKey(istNow.add(const Duration(days: 1))),
                },
              );
              if (mounted) setState(() => exerciseStats = data);
            }, reload: false);
          },
        ),
        TextButton(
          onPressed: s.busy
              ? null
              : () => s.track({'id': e['exercise_id']}, false),
          child: const Text('Stop tracking'),
        ),
      ]),
    ),
    if (exerciseStats != null) exerciseSeries(exerciseStats!),
    title('Workout history'),
    if (s.workoutRows.isEmpty)
      empty('Your completed workouts will appear here.'),
    ...s.completedWorkouts.map(
      (w) => ListTile(
        title: Text(istDisplay(w['finished_at'])),
        subtitle: Text(
          '${((w['duration_seconds'] as num? ?? 0) / 60).round()} minutes',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => s.run(() async {
          s.selectedRow = await s.api.send('GET', '/workouts/${w['id']}');
          s.route = 'workout-saved';
        }, reload: false),
      ),
    ),
  ];
  Widget exerciseSeries(Json e) => block([
    title(
      '${e['name']}',
      subtitle: titleCase('${e['metric'] ?? e['tracking_type']}'),
    ),
    if (objects(e['series']).isEmpty)
      empty('No completed sets in this period.'),
    ExerciseChart(exercise: e),
    ...objects(e['series']).map(
      (v) => row(
        '${v['local_date'] ?? v['date'] ?? ''}',
        v['best_set_load_kg'] != null
            ? '${v['best_set_load_kg']} kg × ${v['reps_at_best_load'] ?? v['best_load_reps'] ?? '—'} reps'
            : e['tracking_type'] == 'duration'
            ? '${v['duration_seconds']} seconds'
            : '${v['total_reps'] ?? '—'} reps',
      ),
    ),
  ]);
  List<Widget> savedSummaries() => [
    title(
      'Saved summaries',
      subtitle: 'Snapshots remain as they were when generated.',
    ),
    if (s.summaryRows.isEmpty)
      empty('No saved summaries yet. Request one from Progress.'),
    ...s.summaryRows.map(
      (r) => block([
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text('Week of ${r['week_start']}', style: H.serif(22)),
          subtitle: Text('Saved ${istDisplay(r['saved_at'])}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => s.fetchSummary(r),
        ),
      ]),
    ),
    action('Generate summary', () => s.go('progress')),
  ];
  List<Widget> summary() {
    final snapshot = s.selectedSnapshot,
        payload = object(s.selectedSnapshot['payload']);
    return [
      title(
        snapshot['status'] == 'saved'
            ? 'Your saved summary'
            : 'Weekly summary preview',
        subtitle: 'Week of ${snapshot['week_start']} · IST',
      ),
      if (payload['is_partial'] == true)
        const Note(
          'This is a partial week. Comparisons use the same elapsed days of the previous week.',
        ),
      metrics(payload),
      block([
        row('Generated', istDisplay(snapshot['generated_at'])),
        row('Data as of', istDisplay(snapshot['source_as_of'])),
        if (snapshot['saved_at'] != null)
          row('Saved', istDisplay(snapshot['saved_at'])),
        if (snapshot['status'] == 'preview')
          row('Preview expires', istDisplay(snapshot['expires_at'])),
      ]),
      title('Tracked exercise snapshots'),
      if (objects(payload['tracked_exercises']).isEmpty)
        empty('No tracked exercise results in this snapshot.'),
      ...objects(payload['tracked_exercises']).map(exerciseSeries),
      title('Previous comparable period'),
      metrics(object(payload['previous_period'])),
      if (snapshot['status'] == 'preview')
        action(
          'Save summary',
          () => s.saveSnapshot(),
          icon: Icons.bookmark_outline,
        ),
      action('Back to progress', () => s.go('progress'), secondary: true),
    ];
  }

  List<Widget> peers() => [
    title(
      'Grow together',
      subtitle: 'Connect by invitation. Choose what each peer can see.',
    ),
    action('Invite by phone', () async {
      final sent = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => InvitePeerDialog(state: s),
      );
      if (sent == true && mounted) toast(context, 'Invitation sent');
    }, icon: Icons.person_add_alt),
    action('Redeem invitation', () async {
      final v = await form('Redeem an invitation', {
        'Invitation token': '',
      }, submit: 'Send connection request');
      if (v != null) await s.redeem(v.values.single);
    }, secondary: true),
    if (s.connectionRows.isEmpty)
      empty('No connections yet. Invite someone you trust.'),
    ...s.connectionRows.map(
      (p) => block([
        Text('${p['display_name']}', style: H.serif(23)),
        Badge(titleCase('${p['status']}')),
        if (p['status'] == 'pending') ...[
          Text(
            p['requested_by'] == s.principalId
                ? 'Waiting for this person to accept your invitation.'
                : 'This person wants to connect with you.',
          ),
          if (p['requested_by'] != s.principalId) ...[
            action('Accept request', () => s.peerAction(p, 'accept')),
            action('Decline', () => s.peerAction(p, 'reject'), secondary: true),
          ],
        ] else ...[
          action(
            'View shared progress',
            () => s.peerProgress(p),
            secondary: true,
          ),
          action('Sharing settings', () {
            s.selectedRow = p;
            s.go('sharing');
          }, secondary: true),
        ],
        Wrap(
          spacing: 12,
          children: [
            TextButton(
              onPressed: s.busy
                  ? null
                  : () async {
                      if (await confirm(
                        context,
                        'Remove connection?',
                        'All sharing permissions between you will be removed.',
                        action: 'Remove',
                      )) {
                        await s.peerAction(p, 'remove');
                      }
                    },
              child: const Text('Remove'),
            ),
            TextButton(
              onPressed: s.busy ? null : () => report(p),
              child: const Text('Report'),
            ),
            TextButton(
              onPressed: s.busy
                  ? null
                  : () async {
                      if (await confirm(
                        context,
                        'Block this peer?',
                        'Your connection and all sharing permissions will be removed.',
                        action: 'Block',
                      )) {
                        await s.peerAction(p, 'block');
                      }
                    },
              child: const Text('Block'),
            ),
          ],
        ),
      ]),
    ),
  ];
  Future<void> report(Json p) async {
    final v = await form(
      'Report ${p['display_name']}',
      {'Reason (spam, harassment, other)': 'other', 'Details': ''},
      multiline: {'Details'},
      submit: 'Send report',
    );
    if (v == null) return;
    if (await s.reportPeer(p, v.values.first, v['Details']!) && mounted) {
      toast(context, 'Report submitted.');
    }
  }

  List<Widget> invite() => [
    title('Invite someone you trust'),
    if (s.invite == null)
      empty('Create an invitation from Peers.')
    else ...[
      const Note(
        'Share this single-use invitation token privately. The person who redeems it sends a request for you to accept.',
      ),
      block([
        SelectableText('${s.invite!['token']}'),
        row('Expires', istDisplay(s.invite!['expires_at'])),
      ]),
      action('Copy invitation', () async {
        await Clipboard.setData(ClipboardData(text: '${s.invite!['token']}'));
        if (mounted) toast(context, 'Invitation copied.');
      }, icon: Icons.copy),
      action(
        'Revoke invitation',
        () => s.run(() async {
          await s.api.send('DELETE', '/peer-invites/${s.invite!['id']}');
          s.invite = null;
          s.route = 'peers';
        }, reload: false),
        secondary: true,
      ),
    ],
  ];
  List<Widget> sharing() {
    final p = s.selectedRow;
    if (p == null) return [empty('Choose a connection first.')];
    final values = object(p['sharing']);
    return [
      title(
        'Sharing with ${p['display_name']}',
        subtitle: 'Each metric is private until you enable it.',
      ),
      block([
        for (final field in {
          'share_habit_rate': 'Habit completion rate',
          'share_workout_count': 'Completed workout count',
          'share_active_days': 'Active days',
        }.entries)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(field.value),
            value: values[field.key] == true,
            onChanged: s.busy
                ? null
                : (v) async {
                    final next = {
                      for (final key in [
                        'share_habit_rate',
                        'share_workout_count',
                        'share_active_days',
                      ])
                        key: key == field.key ? v : values[key] == true,
                    };
                    await s.sharing(p, next);
                  },
          ),
      ]),
      const Note(
        'Phone number, workout details, weight and saved summaries are never shared here.',
      ),
    ];
  }

  List<Widget> peerProgress() {
    final metrics = object(s.peerStats['metrics']);
    return [
      title(
        '${s.peerStats['display_name']}’s progress',
        subtitle: 'Week of ${s.peerStats['week_start']} · IST',
      ),
      if (metrics.isEmpty)
        empty('This peer has not shared any metrics with you.'),
      block([
        if (metrics.containsKey('habit_completion_rate'))
          row('Habit completion', rate(metrics['habit_completion_rate'])),
        if (metrics.containsKey('workout_count'))
          row('Completed workouts', '${metrics['workout_count']}'),
        if (metrics.containsKey('active_days'))
          row('Active days', '${metrics['active_days']}'),
      ]),
      action('Sharing settings', () => s.go('sharing'), secondary: true),
    ];
  }

  List<Widget> reminders() => [
    title('Reminders', subtitle: 'Your preferences are saved in IST.'),
    Note(
      kIsWeb
          ? 'Due reminders appear on Today while this app is open. Closed-browser notifications are not used.'
          : widget.reminders?.delivery.status ?? 'Allow notifications to receive habit reminders on this device.',
    ),
    if (!kIsWeb)
      action('Enable device notifications', () async {
        try {
          await widget.reminders?.enable();
        } catch (_) {
          if (mounted) {
            toast(
              context,
              'Could not enable notifications. Check Android notification settings.',
            );
          }
        }
      }, secondary: true),
    if (s.reminderRows.isEmpty)
      empty('Set a reminder when creating or editing a habit.'),
    ...s.reminderRows.map(
      (r) => block([
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            '${s.habitRows.where((h) => h['id'] == r['habit_id']).firstOrNull?['name'] ?? 'Habit'}',
          ),
          subtitle: Text('${r['local_time']} IST'),
          value: r['enabled'] == true,
          onChanged: s.busy
              ? null
              : (v) => s.run(() async {
                  await s.api.send(
                    'PATCH',
                    '/reminders/${r['id']}',
                    body: {'expected_version': r['version'], 'enabled': v},
                  );
                }),
        ),
        TextButton(
          onPressed: s.busy
              ? null
              : () {
                  final h = s.habitRows
                      .where((h) => h['id'] == r['habit_id'])
                      .firstOrNull;
                  if (h != null) editHabit(h);
                },
          child: const Text('Edit schedule'),
        ),
        TextButton(
          onPressed: s.busy
              ? null
              : () => s.run(() async {
                  await s.api.send(
                    'DELETE',
                    '/reminders/${r['id']}',
                    body: {'expected_version': r['version']},
                  );
                }),
          child: const Text('Delete reminder'),
        ),
      ]),
    ),
  ];
  List<Widget> settings() => [
    GestureDetector(
      onLongPress: () => openDeviceSettings(context, s),
      child: title('FitTribe', subtitle: 'Profile & settings'),
    ),
    block([
      row('Name', s.displayName),
      row('Phone', s.maskedPhone),
      row('Timezone', 'India Standard Time (UTC+05:30)'),
      action('Edit display name', () async {
        final v = await form('Display name', {'Name': s.displayName});
        if (v != null) {
          await s.run(() async {
            await s.api.send(
              'PATCH',
              '/me',
              body: {'display_name': v.values.single.trim()},
            );
          });
        }
      }, secondary: true),
    ]),
    SwitchListTile(
      title: const Text('Reminder preferences'),
      subtitle: const Text(
        'Enable habit reminders in IST. Android also needs notification permission on this device.',
      ),
      value: s.profile['notification_enabled'] == true,
      onChanged: s.busy
          ? null
          : (v) => s.run(() async {
              await s.api.send(
                'PATCH',
                '/me',
                body: {'notification_enabled': v},
              );
            }),
    ),
    action('Change password', () async {
      final v = await form(
        'Change password',
        {
          'Current password': '',
          'New password (10–128 bytes)': '',
          'Confirm new password': '',
        },
        secret: {
          'Current password',
          'New password (10–128 bytes)',
          'Confirm new password',
        },
      );
      if (v == null) return;
      final next = v['New password (10–128 bytes)']!;
      if (utf8.encode(next).length < 10 ||
          utf8.encode(next).length > 128 ||
          next != v['Confirm new password']) {
        s.error = 'Use a 10–128 byte password and matching confirmation.';
        s.notifyListeners();
        return;
      }
      if (await s.changePassword(v['Current password']!, next) && mounted) {
        toast(
          context,
          'Password updated. Previous sessions have been revoked.',
        );
      }
    }, secondary: true),
    action(
      'Privacy policy',
      () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => const PrivacyPolicyPage()),
      ),
      secondary: true,
    ),
    action(
      'Delete account',
      () async {
        final deleted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => DeleteAccountDialog(state: s),
        );
        if (deleted == true && mounted) {
          toast(context, 'Your account has been deleted.');
        }
      },
      icon: Icons.delete_forever_outlined,
      secondary: true,
    ),
    action(
      'Log out on this device',
      () async {
        if (await confirm(
          context,
          'Log out?',
          'Cached personal data on this device will be cleared.',
          action: 'Log out',
        )) {
          await s.signOut();
        }
      },
      icon: Icons.logout,
      secondary: true,
    ),
    action('Log out everywhere', () async {
      if (await confirm(
        context,
        'Log out everywhere?',
        'All current user credentials will stop working, including on other devices.',
        action: 'Log out everywhere',
      )) {
        await s.signOut(everywhere: true);
      }
    }, secondary: true),
  ];
  Future<void> editExercise([Json? old]) async {
    final name = TextEditingController(text: old?['name']?.toString() ?? '');
    final instructions = TextEditingController(
      text: old?['instructions']?.toString() ?? '',
    );
    final muscles = TextEditingController(
      text: (old?['muscle_codes'] as List? ?? []).join(', '),
    );
    final equipment = TextEditingController(
      text: (old?['equipment_codes'] as List? ?? []).join(', '),
    );
    var difficulty = old?['difficulty']?.toString() ?? 'beginner';
    var tracking = old?['tracking_type']?.toString() ?? 'reps_load';
    String? error;
    final fields = await showDialog<Json>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(
            old == null ? 'New exercise' : 'Edit exercise',
            style: H.serif(24),
          ),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: gap([
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Exercise name',
                    ),
                  ),
                  TextField(
                    controller: instructions,
                    minLines: 3,
                    maxLines: 7,
                    decoration: const InputDecoration(
                      labelText: 'Instructions',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: difficulty,
                    decoration: const InputDecoration(labelText: 'Difficulty'),
                    items: ['beginner', 'intermediate', 'advanced']
                        .map(
                          (v) => DropdownMenuItem(
                            value: v,
                            child: Text(titleCase(v)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => update(() => difficulty = v!),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: tracking,
                    decoration: const InputDecoration(
                      labelText: 'Tracking type',
                    ),
                    items: ['reps_load', 'reps_only', 'duration']
                        .map(
                          (v) => DropdownMenuItem(
                            value: v,
                            child: Text(titleCase(v)),
                          ),
                        )
                        .toList(),
                    onChanged: old?['first_used_at'] != null
                        ? null
                        : (v) => update(() => tracking = v!),
                  ),
                  TextField(
                    controller: muscles,
                    decoration: const InputDecoration(
                      labelText: 'Muscle codes (comma separated)',
                      helperText:
                          'Lowercase letters, digits, underscore or hyphen',
                    ),
                  ),
                  TextField(
                    controller: equipment,
                    decoration: const InputDecoration(
                      labelText: 'Equipment codes (comma separated)',
                    ),
                  ),
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ]),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final muscleCodes = muscles.text
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .toSet()
                    .toList();
                final equipmentCodes = equipment.text
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .toSet()
                    .toList();
                if (name.text.trim().isEmpty ||
                    utf8.encode(name.text.trim()).length > 150 ||
                    utf8.encode(instructions.text).length > 20000 ||
                    muscleCodes.length > 30 ||
                    equipmentCodes.length > 30 ||
                    [
                      ...muscleCodes,
                      ...equipmentCodes,
                    ].any((v) => !RegExp(r'^[a-z0-9_-]{1,50}$').hasMatch(v))) {
                  update(() => error = 'Enter a name and valid codes.');
                  return;
                }
                Navigator.pop(c, {
                  'name': name.text.trim(),
                  'instructions': instructions.text,
                  'difficulty': difficulty,
                  'tracking_type': tracking,
                  'muscle_codes': muscleCodes,
                  'equipment_codes': equipmentCodes,
                });
              },
              child: const Text('Save exercise'),
            ),
          ],
        ),
      ),
    );
    if (fields != null) await s.saveExercise(old, fields);
    Future<void>.delayed(const Duration(milliseconds: 300), () {
      name.dispose();
      instructions.dispose();
      muscles.dispose();
      equipment.dispose();
    });
  }

  Future<void> upload(Json e) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || bytes.length > 5242880) {
        s.error = 'Choose a PNG or JPEG image up to 5 MB.';
        s.notifyListeners();
        return;
      }
      final mime = bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50
          ? 'image/png'
          : 'image/jpeg';
      await s.uploadImage(e, bytes, mime);
    } catch (e) {
      s.error = s.message(e);
      s.notifyListeners();
    }
  }

  List<Widget> adminEditor() {
    final selected = s.selectedRow;
    if (selected == null) {
      return [empty('Select an exercise from the catalog.')];
    }
    final e =
        s.adminRows.where((r) => r['id'] == selected['id']).firstOrNull ??
        selected;
    final archived = e['status'] == 'archived';
    return [
      title(
        '${e['name']}',
        subtitle: '${titleCase('${e['status']}')} · Version ${e['version']}',
      ),
      block([
        row('Difficulty', titleCase('${e['difficulty']}')),
        row('Tracking type', titleCase('${e['tracking_type']}')),
        Text('${e['instructions'] ?? ''}', style: const TextStyle(height: 1.6)),
      ]),
      if (e['illustration_key'] != null)
        ExerciseArtwork(
          artworkKey: '${e['illustration_key']}',
          name: '${e['name']}',
        )
      else if (s.extendedFeatures && e['media_url'] != null)
        media('${e['media_url']}'),
      if (s.extendedFeatures && e['pending_media_asset_id'] != null)
        const Note(
          'An approved image is pending. Publish to make it visible in the user catalog.',
        ),
      if (!archived) ...[
        action('Edit details', () => editExercise(e), secondary: true),
        if (s.extendedFeatures)
          action(
            'Upload image',
            () => upload(e),
            icon: Icons.upload_file,
            secondary: true,
          ),
        if (s.extendedFeatures)
          action(
            'Generate image',
            () async {
              final v = await form(
                'Generate exercise illustration',
                {
                  'Prompt':
                      'A clear fitness illustration demonstrating ${e['name']}. Show correct posture against a neutral background.',
                  'Style': 'Clear fitness illustration',
                },
                multiline: {'Prompt'},
                submit: 'Request image',
              );
              if (v != null) {
                await s.generateImage(e, v['Prompt']!, v['Style']!);
              }
            },
            icon: Icons.auto_awesome,
            secondary: true,
          ),
        action(
          'Publish exercise',
          () => s.exerciseAction(e, 'publish'),
          icon: Icons.publish,
        ),
        TextButton(
          onPressed: s.busy
              ? null
              : () async {
                  if (await confirm(
                    context,
                    'Archive exercise?',
                    'The exercise will leave the user catalog. Existing workout history is retained. This cannot be reversed.',
                    action: 'Archive',
                  )) {
                    await s.exerciseAction(e, 'archive');
                  }
                },
          child: const Text('Archive exercise'),
        ),
      ] else
        const Note(
          'Archived exercises remain in existing histories and cannot be republished.',
        ),
    ];
  }

  List<Widget> jobs() => [
    title(
      'Image jobs',
      subtitle: 'Review generated candidates before approval and publication.',
    ),
    action('Refresh statuses', refresh, icon: Icons.refresh, secondary: true),
    if (s.jobRows.isEmpty)
      empty(
        'No image generation requests yet. Manual image upload is available in each exercise.',
      ),
    ...s.jobRows.map(
      (j) => block([
        Text(
          '${s.adminRows.where((e) => e['id'] == j['exercise_id']).firstOrNull?['name'] ?? 'Exercise image'}',
          style: H.serif(23),
        ),
        Badge(titleCase('${j['status']}')),
        Text('${j['prompt'] ?? ''}'),
        row('Requested', istDisplay(j['created_at'])),
        if (j['status'] == 'unknown')
          const Note(
            'The provider outcome is unknown. Contact the operator before making another potentially paid request.',
          ),
        if (j['status'] == 'failed')
          const Note(
            'Generation failed. You can upload an image from the exercise editor.',
          ),
        for (final candidate in objects(j['candidates'])) ...[
          if (candidate['preview_url'] != null)
            media('${candidate['preview_url']}'),
          if (j['status'] == 'succeeded' && candidate['state'] != 'rejected')
            action(
              'Approve this candidate',
              () => s.imageAction(j, 'approve', assetId: '${candidate['id']}'),
            ),
        ],
        if (j['status'] == 'succeeded')
          action('Discard candidates', () async {
            if (await confirm(
              context,
              'Discard generated images?',
              'Unreferenced candidates will no longer be available.',
              action: 'Discard',
            )) {
              await s.imageAction(j, 'discard');
            }
          }, secondary: true),
      ]),
    ),
  ];
  Future<void> accountAction(String action) async {
    final user = s.foundUser;
    if (user == null) return;
    final reset = action == 'password-reset';
    final v = await form(
      reset
          ? 'Reset password'
          : action == 'suspend'
          ? 'Suspend account'
          : 'Revoke all access',
      {
        'Reason': '',
        if (reset) ...{
          'Administrator password': '',
          'Temporary password (10–128 bytes)': '',
        },
      },
      secret: {'Administrator password', 'Temporary password (10–128 bytes)'},
      submit: reset ? 'Reset password' : 'Confirm',
    );
    if (v == null) return;
    if (v['Reason']!.trim().isEmpty) {
      s.error = 'Enter a reason for this action.';
      s.notifyListeners();
      return;
    }
    final temp = v['Temporary password (10–128 bytes)'];
    if (reset &&
        (utf8.encode(temp!).length < 10 || utf8.encode(temp).length > 128)) {
      s.error = 'Use a temporary password between 10 and 128 UTF-8 bytes.';
      s.notifyListeners();
      return;
    }
    final ok = await s.userAction(action, {
      'reason': v['Reason']!.trim(),
      if (action != 'suspend')
        'expected_credential_version': user['credential_version'],
      if (reset) ...{
        'admin_password': v['Administrator password'],
        'temporary_password': temp,
        'request_id': const Uuid().v4(),
      },
    });
    if (ok && mounted) {
      toast(
        context,
        reset
            ? 'Password reset. Share the temporary password privately with the user.'
            : 'Account access updated.',
      );
    }
  }

  List<Widget> users() => [
    title(
      'Account support',
      subtitle: 'Find one account by its exact Indian mobile number.',
    ),
    TextField(
      controller: lookup,
      keyboardType: TextInputType.phone,
      maxLength: 10,
      decoration: const InputDecoration(
        labelText: 'Mobile number',
        prefixText: '+91 ',
      ),
    ),
    action('Find user', () {
      if (!validPhone(lookup.text.trim())) {
        s.error = 'Enter a valid 10-digit Indian mobile number.';
        s.notifyListeners();
        return;
      }
      s.lookupUser(lookup.text);
    }, icon: Icons.search),
    if (s.foundUser != null)
      block([
        Text('${s.foundUser!['display_name']}', style: H.serif(24)),
        row('Status', '${s.foundUser!['status']}'),
        row('Credential version', '${s.foundUser!['credential_version']}'),
        row(
          'Password change required',
          s.foundUser!['must_change_password'] == true ? 'Yes' : 'No',
        ),
        action('Reset password', () => accountAction('password-reset')),
        action(
          'Revoke all access',
          () => accountAction('revoke-access'),
          secondary: true,
        ),
        action(
          'Suspend account',
          () => accountAction('suspend'),
          secondary: true,
        ),
      ]),
  ];
  List<Widget> reports() => [
    title(
      'Reports',
      subtitle: 'Review submitted peer reports and record a decision.',
    ),
    if (s.reportRows.isEmpty) empty('There are no reports to review.'),
    ...s.reportRows.map(
      (r) => block([
        Text(titleCase('${r['reason_code']}'), style: H.serif(23)),
        Badge(titleCase('${r['status']}')),
        Text('${r['details'] ?? ''}'),
        row('Reported user', '${r['reported_user_id']}'),
        row('Submitted', istDisplay(r['created_at'])),
        if (!{'resolved', 'dismissed'}.contains(r['status'])) ...[
          action(
            'Mark resolved',
            () => s.run(() async {
              await s.api.send(
                'PATCH',
                '/admin/reports/${r['id']}',
                body: {'status': 'resolved'},
              );
            }),
          ),
          action(
            'Dismiss report',
            () => s.run(() async {
              await s.api.send(
                'PATCH',
                '/admin/reports/${r['id']}',
                body: {'status': 'dismissed'},
              );
            }),
            secondary: true,
          ),
        ],
      ]),
    ),
  ];
  @override
  Widget build(BuildContext context) {
    final route =
        !s.extendedFeatures && ConnectedState.deferredRoutes.contains(s.route)
        ? 'unavailable'
        : s.route;
    final section = s.admin
        ? route == 'admin-jobs'
              ? 'Image jobs'
              : route == 'admin-users'
              ? 'Users'
              : route == 'admin-reports'
              ? 'Reports'
              : 'Exercises'
        : route.contains('habit')
        ? 'Habits'
        : route.contains('exercise') || route == 'workout'
        ? 'Exercise'
        : route.contains('progress') ||
              route.contains('summary') ||
              route.contains('summaries') ||
              route == 'tracked'
        ? 'Progress'
        : {'peers', 'invite', 'sharing', 'peer-progress'}.contains(route)
        ? 'Peers'
        : 'Today';
    final children = switch (route) {
      'today' => today(),
      'habits' => habits(),
      'habit-detail' => habitDetail(),
      'exercises' => catalog(),
      'exercise-detail' => exerciseDetail(),
      'workout' => workout(),
      'workout-saved' => workoutDetail(),
      'progress' || 'tracked' || 'generate-summary' => progress(),
      'saved-summaries' => savedSummaries(),
      'summary-preview' || 'saved-summary' => summary(),
      'peers' => peers(),
      'invite' => invite(),
      'sharing' => sharing(),
      'peer-progress' => peerProgress(),
      'settings' || 'profile' => settings(),
      'reminders' => reminders(),
      'admin-catalog' => catalog(admin: true),
      'admin-editor' => adminEditor(),
      'admin-jobs' => jobs(),
      'admin-users' => users(),
      'admin-reports' => reports(),
      _ => [empty('This page is unavailable.'), action('Back', s.back)],
    };
    return HealthShell(
      state: s,
      title: section,
      section: section,
      admin: s.admin,
      showBack: !{
        'today',
        'habits',
        'exercises',
        'progress',
        'peers',
        'admin-catalog',
        'admin-jobs',
        'admin-users',
        'admin-reports',
      }.contains(route),
      action: IconButton(
        tooltip: 'Refresh',
        onPressed: s.busy ? null : refresh,
        icon: const Icon(Icons.refresh),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          if (s.busy) const LinearProgressIndicator(),
          if (s.offline)
            const Note(
              'Showing previously loaded data. Refresh to check the latest server state.',
            ),
          if (s.error != null)
            Material(
              color: H.apricot.withValues(alpha: .2),
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                title: Text(s.error!),
                trailing: IconButton(
                  tooltip: 'Dismiss error',
                  onPressed: () {
                    s.error = null;
                    s.notifyListeners();
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ...children,
        ], space: 22),
      ),
    );
  }
}
