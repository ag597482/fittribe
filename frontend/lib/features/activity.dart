import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';

import 'package:flutter/material.dart' hide Badge;

import '../core/state.dart';
import '../core/ui.dart';

Widget? activityScreen(HealthState s) => switch (s.route) {
  'today' => _Today(s),
  'habits' => _Habits(s),
  'habit-add' || 'habit-edit' => _HabitEditor(
    s,
    key: ValueKey('${s.route}-${s.selectedHabitId}'),
  ),
  'habit-detail' => _HabitDetail(s),
  'exercises' => _Catalog(s),
  'exercise-detail' => _ExerciseDetail(s),
  'workout' => _WorkoutEditor(s),
  'workout-saved' || 'workout-detail' => _WorkoutResult(s),
  _ => null,
};

String _number(num n) => n % 1 == 0 ? n.toStringAsFixed(0) : n.toString();
bool _isHydration(Habit h) =>
    h.numeric && {'ml', 'l'}.contains(h.unit.trim().toLowerCase());
double _inLiters(Habit h, double value) =>
    h.unit.trim().toLowerCase() == 'ml' ? value / 1000 : value;
String _numericProgress(Habit h) => _isHydration(h)
    ? '${_number(_inLiters(h, h.total))} / ${_number(_inLiters(h, h.target))} L'
    : '${_number(h.total)} / ${_number(h.target)} ${h.unit}';
void _addWater(HealthState s, Habit h, double milliliters) {
  h.total += h.unit.trim().toLowerCase() == 'l'
      ? milliliters / 1000
      : milliliters;
  s.changed();
}

String _habitTarget(Habit h) => h.numeric
    ? '${_number(h.total)} / ${_number(h.target)} ${h.unit}'
    : h.complete
    ? 'Completed today'
    : 'Ready when you are';
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

Future<void> _updateHabit(BuildContext context, HealthState s, Habit h) async {
  if (!h.numeric) {
    s.toggleHabit(h);
    return;
  }
  final controller = TextEditingController(text: _number(h.total));
  final form = GlobalKey<FormState>();
  final value = await showDialog<double>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Update ${h.name.toLowerCase()}', style: H.serif(22)),
      content: Form(
        key: form,
        child: Field(
          'Today’s total (${h.unit})',
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) =>
              double.tryParse(v ?? '') == null ||
                  double.parse(v!) < 0 ||
                  !double.parse(v).isFinite
              ? 'Enter a valid total of 0 or more'
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(c, double.parse(controller.text));
            }
          },
          child: const Text('Save total'),
        ),
      ],
    ),
  );
  if (value != null) {
    h.total = value;
    s.changed();
  }
}

Widget _photo(
  String name, {
  double height = 160,
  String? title,
  String? caption,
}) => ClipRRect(
  borderRadius: BorderRadius.circular(14),
  child: SizedBox(
    height: height,
    width: double.infinity,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/stitch_images/$name.png', fit: BoxFit.cover),
        if (title != null)
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0xBB123F30)],
              ),
            ),
          ),
        if (title != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: H.serif(20, color: Colors.white)),
                if (caption != null)
                  Text(
                    caption,
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
              ],
            ),
          ),
      ],
    ),
  ),
);
IconData _habitIcon(Habit h) => switch (h.id) {
  'water' => Icons.water_drop_outlined,
  'stretch' => Icons.self_improvement,
  'read' => Icons.menu_book_outlined,
  _ => Icons.directions_walk,
};
Widget _roundIcon(IconData icon) => CircleAvatar(
  radius: 20,
  backgroundColor: H.mint,
  child: Icon(icon, size: 21, color: H.green),
);
Widget _mintBox(Widget child, {double padding = 14}) => Container(
  width: double.infinity,
  padding: EdgeInsets.all(padding),
  decoration: BoxDecoration(
    color: H.mint,
    borderRadius: BorderRadius.circular(12),
  ),
  child: child,
);
Widget _dayDots(Habit h) => Row(
  mainAxisAlignment: MainAxisAlignment.spaceBetween,
  children: [
    for (var i = 0; i < 7; i++)
      Flexible(
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: h.days.contains(i) ? H.green : H.sage,
          ),
          child: Text(
            _weekdays[i][0],
            style: TextStyle(
              fontSize: 11,
              color: h.days.contains(i) ? Colors.white : H.muted,
            ),
          ),
        ),
      ),
  ],
);
Widget _sourceIcon(String id, {double size = 48}) => Container(
  width: size,
  height: size,
  padding: EdgeInsets.all(size / 4),
  decoration: BoxDecoration(
    color: H.mint,
    borderRadius: BorderRadius.circular(12),
  ),
  child: SvgPicture.asset('assets/stitch_vectors/$id.svg'),
);

class _Today extends StatelessWidget {
  const _Today(this.s);
  final HealthState s;
  Widget anchor(BuildContext context, Habit h) => _mintBox(
    Column(
      children: [
        Row(
          children: [
            if (h.numeric)
              Icon(
                _isHydration(h)
                    ? Icons.water_drop_outlined
                    : Icons.flag_outlined,
                size: 20,
              )
            else
              SizedBox(
                width: 30,
                child: Checkbox(
                  value: h.complete,
                  onChanged: (_) => s.toggleHabit(h),
                ),
              ),
            const SizedBox(width: 8),
            Expanded(
              child: InkWell(
                onTap: () {
                  s.selectedHabitId = h.id;
                  s.go('habit-detail');
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isHydration(h) ? 'Hydration' : h.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      h.numeric
                          ? (_isHydration(h)
                                ? 'Target ${_number(_inLiters(h, h.target))} L'
                                : 'Target ${_number(h.target)} ${h.unit}')
                          : h.id == 'walk'
                          ? '30 mins · ${h.time} IST${h.complete ? ' · Done' : ''}'
                          : h.id == 'stretch'
                          ? '15 mins routine · Pre-noon'
                          : 'Mindful reading${h.complete ? ' · Done' : ''}',
                      style: const TextStyle(fontSize: 10, color: H.muted),
                    ),
                  ],
                ),
              ),
            ),
            if (!h.numeric) Icon(_habitIcon(h), size: 18),
          ],
        ),
        if (h.numeric) ...[
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Text(
                  _numericProgress(h),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: H.sage,
                  minimumSize: const Size(70, 32),
                ),
                onPressed: () => _isHydration(h)
                    ? _addWater(s, h, 250)
                    : _updateHabit(context, s, h),
                child: Text(
                  _isHydration(h) ? '+ 250 mL' : 'Update total',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: (h.total / h.target).clamp(0, 1),
            minHeight: 6,
            borderRadius: BorderRadius.circular(10),
            backgroundColor: H.sage,
          ),
        ],
      ],
    ),
    padding: 12,
  );
  Widget desktopAnchor(BuildContext context, Habit h) => Panel(
    padding: 18,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: h.complete ? H.green : H.mint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            h.complete ? Icons.check_circle_outline : _habitIcon(h),
            color: h.complete ? Colors.white : H.green,
            size: 21,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () {
                  s.selectedHabitId = h.id;
                  s.go('habit-detail');
                },
                child: Text(h.name, style: H.serif(20)),
              ),
              const SizedBox(height: 5),
              Text(
                h.numeric
                    ? (_isHydration(h)
                          ? 'Morning hydration · ${h.time} IST'
                          : 'Daily target: ${_number(h.target)} ${h.unit}')
                    : h.id == 'walk'
                    ? '30 mins outdoor stroll · ${h.time} IST'
                    : h.id == 'stretch'
                    ? '15 mins gentle movement'
                    : '10 mins quiet contemplation',
                style: const TextStyle(fontSize: 11, color: H.muted),
              ),
              const SizedBox(height: 10),
              if (h.numeric) ...[
                Text(
                  _isHydration(h)
                      ? 'Logged: ${_number(_inLiters(h, h.total))} L of ${_number(_inLiters(h, h.target))} L'
                      : 'Logged: ${_number(h.total)} ${h.unit} of ${_number(h.target)} ${h.unit}',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: (h.total / h.target).clamp(0, 1),
                  minHeight: 5,
                  backgroundColor: H.sage,
                  borderRadius: BorderRadius.circular(8),
                ),
              ] else
                Text(
                  h.complete
                      ? 'Completed today · IST'
                      : 'Ready for your next small step',
                  style: const TextStyle(fontSize: 10, color: H.muted),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        if (h.numeric)
          TextButton(
            style: TextButton.styleFrom(backgroundColor: H.mint),
            onPressed: () => _isHydration(h)
                ? _addWater(s, h, 250)
                : _updateHabit(context, s, h),
            child: Text(
              _isHydration(h) ? '+250 mL' : 'Update total',
              style: const TextStyle(fontSize: 11),
            ),
          )
        else
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: h.complete ? H.mint : H.green,
              foregroundColor: h.complete ? H.green : Colors.white,
            ),
            onPressed: () => s.toggleHabit(h),
            child: Text(
              h.complete ? 'Done' : 'Mark Done',
              style: const TextStyle(fontSize: 11),
            ),
          ),
      ],
    ),
  );
  Widget movement({bool web = false}) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        const Badge('Daily Movement'),
        if (web)
          _photo(
            '6b5bd6845a61742a',
            height: 180,
            title: 'Upper Kinetic Chain',
            caption: 'Dumbbell shoulder press · Strength cadence',
          ),
        if (!web)
          const Heading(
            'Gentle Strength & Core',
            size: 21,
            subtitle: 'Scheduled for 40 minutes at moderate tempo.',
          ),
        ActionButton(
          s.draftSets.isEmpty ? 'Start workout' : 'Resume workout',
          icon: Icons.play_arrow_outlined,
          onPressed: () => s.startWorkout(),
        ),
        TextButton(
          onPressed: () => s.go('exercises'),
          child: const Text(
            'Choose exercise or resume routine',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ], space: 12),
    ),
  );
  Widget saved({bool web = false}) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _roundIcon(Icons.auto_stories_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Heading(
                web ? 'Saved Snapshots' : 'Review saved summaries',
                size: web ? 22 : 17,
                subtitle: web ? null : 'Weekly synthesis preview · Last 7 days',
              ),
            ),
            IconButton(
              tooltip: 'View saved summaries',
              onPressed: () => s.go('saved-summaries'),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        if (web) ...[
          const SizedBox(height: 14),
          ...s.summaries.reversed
              .take(2)
              .map(
                (v) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _mintBox(
                    InkWell(
                      onTap: () {
                        s.selectedSummaryId = v.id;
                        s.go('saved-summary');
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            v.week,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${v.habitPercent}% Habits · ${v.workoutCount} Workouts · ${v.minutes} mins',
                            style: const TextStyle(fontSize: 11),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Saved ${stamp(v.savedAt!)}',
                            style: const TextStyle(
                              fontSize: 10,
                              color: H.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ActionButton(
            'Generate new weekly summary',
            secondary: true,
            onPressed: () => s.go('generate-summary'),
          ),
        ],
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final web = MediaQuery.sizeOf(context).width >= 1000;
    final active = s.habits.where((h) => !h.archived).toList();
    final count = s.completedHabits;
    final percent = active.isEmpty ? 0 : count * 100 ~/ active.length;
    final balance = Panel(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Daily Balance', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$count',
                        style: const TextStyle(
                          fontSize: 38,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: ' of ${active.length} habits',
                        style: H.serif(19),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Unrushed morning flow. Halfway through your conscious intentions.',
                  style: TextStyle(fontSize: 13, color: H.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          SizedBox(
            width: 76,
            height: 76,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: percent / 100,
                    strokeWidth: 7,
                    backgroundColor: H.sage,
                    color: H.green,
                    strokeCap: StrokeCap.round,
                  ),
                ),
                Text(
                  '$percent%',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final anchors = web
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text('Due Habits & Rituals', style: H.serif(26)),
                  Badge('$count of ${active.length} Completed'),
                ],
              ),
              ...active.map((h) => desktopAnchor(context, h)),
            ], space: 16),
          )
        : Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Row(
                  children: [
                    const Icon(Icons.spa_outlined, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        web ? 'Due Habits & Rituals' : "Today's Anchors",
                        style: H.serif(22),
                      ),
                    ),
                    if (web) Badge('$count of ${active.length} completed'),
                  ],
                ),
                ...active.map((h) => anchor(context, h)),
              ], space: 10),
            ),
          );
    return HealthShell(
      state: s,
      title: 'Today',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Heading(
            web
                ? 'Namaste, ${s.displayName}'
                : 'Good morning, ${s.displayName}',
            eyebrow: 'Rituals & Rhythm',
            subtitle: '${_weekdays[istNow.weekday - 1]}, ${stamp(istNow)}',
            size: web ? 36 : 28,
          ),
          if (web)
            const Note(
              'Reminders appear while the app is open. Reminder preferences and delivery are a local preview.',
              icon: Icons.notifications_active_outlined,
            ),
          if (web)
            AdaptiveColumns(
              main: Column(
                children: gap([
                  anchors,
                  Panel(
                    child: Row(
                      children: [
                        SizedBox(
                          width: 140,
                          child: _photo('be4a8e23fafc976f', height: 148),
                        ),
                        const SizedBox(width: 20),
                        const Expanded(
                          child: Heading(
                            '“Rhythm over intensity.”',
                            size: 25,
                            subtitle: 'Small, intentional repetitions compose a steady daily practice.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              ),
              side: Column(
                children: gap([
                  movement(web: true),
                  saved(web: true),
                  const Note(
                    'Indian Metric · kg, mL, km\nIndian Standard Time · UTC+05:30',
                  ),
                ]),
              ),
            ),
          if (!web) ...[
            balance,
            anchors,
            movement(),
            Panel(
              padding: 16,
              child: _photo(
                'a6d3dc9f0fdf5126',
                height: 180,
                title: '“Sthira sukham asanam”',
                caption: 'Steady, balanced, and at ease with the day.',
              ),
            ),
            saved(),
          ],
        ], space: 20),
      ),
    );
  }
}

class _Habits extends StatefulWidget {
  const _Habits(this.s);
  final HealthState s;
  @override
  State<_Habits> createState() => _HabitsState();
}

class _HabitsState extends State<_Habits> {
  bool archived = false;
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final items = s.habits.where((h) => h.archived == archived).toList();
    return HealthShell(
      state: s,
      title: 'Habits',
      section: 'Habits',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Row(
            children: [
              const Expanded(
                child: Heading('Your habits', eyebrow: 'Quiet Discipline'),
              ),
              FilledButton.icon(
                onPressed: () => s.go('habit-add'),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add habit'),
              ),
            ],
          ),
          _mintBox(
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/stitch_images/29884abd1af984a8.png',
                    width: 58,
                    height: 58,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Heading(
                    'Nourish steady rhythms',
                    size: 20,
                    subtitle: 'Small, intentional repetitions compose long-term vitality.',
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: H.mint,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Row(
              children: [
                for (final v in [false, true])
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: archived == v
                            ? H.green
                            : Colors.transparent,
                        foregroundColor: archived == v ? Colors.white : H.muted,
                      ),
                      onPressed: () => setState(() => archived = v),
                      child: Text(
                        v
                            ? 'Archived'
                            : 'Active (${s.habits.where((h) => !h.archived).length})',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (items.isEmpty)
            const Panel(
              child: Heading(
                'No archived practices',
                size: 23,
                subtitle: 'Practices you pause will rest here without losing their history.',
              ),
            ),
          ...items.map(
            (h) => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Row(
                    children: [
                      _roundIcon(_habitIcon(h)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            s.selectedHabitId = h.id;
                            s.go('habit-detail');
                          },
                          child: Heading(
                            h.name,
                            size: 21,
                            subtitle: h.numeric
                                ? 'Daily target: ${_number(h.target)} ${h.unit}'
                                : h.id == 'walk'
                                ? 'Daily target: 30 mins · 3 km'
                                : h.id == 'stretch'
                                ? 'Daily target: 15 mins'
                                : 'Daily target: 10 mins',
                          ),
                        ),
                      ),
                      if (h.numeric && !archived)
                        IconButton(
                          tooltip: _isHydration(h)
                              ? 'Log 250 mL'
                              : 'Update total',
                          onPressed: () => _isHydration(h)
                              ? _addWater(s, h, 250)
                              : _updateHabit(context, s, h),
                          icon: const Icon(Icons.add_circle_outline),
                        )
                      else
                        IconButton(
                          tooltip: 'Update ${h.name}',
                          onPressed: archived
                              ? null
                              : () => _updateHabit(context, s, h),
                          icon: Icon(
                            h.complete
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: H.green,
                          ),
                        ),
                    ],
                  ),
                  if (h.numeric) ...[
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Current intake',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        Text(
                          _habitTarget(h),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    LinearProgressIndicator(
                      value: (h.total / h.target).clamp(0, 1),
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(9),
                      backgroundColor: H.sage,
                    ),
                  ],
                  _dayDots(h),
                  Wrap(
                    spacing: 20,
                    runSpacing: 8,
                    children: [
                      Badge('${h.streak} days streak', color: H.apricot),
                      Text(
                        h.complete
                            ? 'Completed today'
                            : h.reminder
                            ? '${h.time} IST'
                            : 'Scheduled today',
                        style: const TextStyle(fontSize: 11, color: H.muted),
                      ),
                    ],
                  ),
                ], space: 18),
              ),
            ),
          ),
          _mintBox(
            Row(
              children: [
                ClipOval(
                  child: Image.asset(
                    'assets/stitch_images/c9251c3ef6a91f4e.png',
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'Consistency over intensity.\nMake room for the practices that matter.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _HabitEditor extends StatefulWidget {
  const _HabitEditor(this.s, {super.key});
  final HealthState s;
  @override
  State<_HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends State<_HabitEditor> {
  final form = GlobalKey<FormState>();
  late final TextEditingController name, target, unit;
  late bool numeric, reminder;
  late Set<int> days;
  late String time;
  Habit? original;
  @override
  void initState() {
    super.initState();
    original = widget.s.route == 'habit-edit' ? widget.s.selectedHabit : null;
    name = TextEditingController(text: original?.name ?? 'Drink water');
    target = TextEditingController(
      text: original == null ? '2000' : _number(original!.target),
    );
    unit = TextEditingController(text: original?.unit ?? 'mL');
    numeric = original?.numeric ?? true;
    reminder = original?.reminder ?? true;
    days = original == null ? {0, 1, 2, 3, 4, 5, 6} : {...original!.days};
    time = original?.time ?? '8:00 AM';
  }

  @override
  void dispose() {
    name.dispose();
    target.dispose();
    unit.dispose();
    super.dispose();
  }

  void save() {
    if (!form.currentState!.validate()) return;
    if (days.isEmpty) {
      toast(context, 'Choose at least one day');
      return;
    }
    widget.s.saveHabit(
      Habit(
        original?.id ?? 'h${DateTime.now().microsecondsSinceEpoch}',
        name.text.trim(),
        numeric: numeric,
        target: numeric ? double.parse(target.text) : 1,
        unit: numeric ? unit.text.trim() : '',
        total: original?.total ?? 0,
        days: days.toList()..sort(),
        reminder: reminder,
        time: time,
        streak: original?.streak ?? 0,
        archived: original?.archived ?? false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => HealthShell(
    state: widget.s,
    title: 'Habit Builder',
    section: 'Habits',
    showBack: true,
    child: Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Heading(
            original == null ? 'Nurture a new rhythm' : 'Refine your rhythm',
            eyebrow: 'Ritual Architect',
            subtitle: 'Small, repeatable acts root deepest. Design your daily cadence with mindful clarity.',
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Field(
                  'Habit name',
                  controller: name,
                  prefix: const Icon(Icons.water_drop_outlined),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Give your habit a name'
                      : v.trim().length > 60
                      ? 'Use 60 characters or fewer'
                      : null,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    const Text(
                      'Recommended:',
                      style: TextStyle(fontSize: 10, color: H.muted),
                    ),
                    ActionChip(
                      label: const Text(
                        'Drink water',
                        style: TextStyle(fontSize: 11),
                      ),
                      onPressed: () => name.text = 'Drink water',
                    ),
                    ActionChip(
                      label: const Text(
                        'Evening promenade',
                        style: TextStyle(fontSize: 11),
                      ),
                      onPressed: () => name.text = 'Evening promenade',
                    ),
                  ],
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tracking method', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 12),
                _mintBox(
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('Numeric goal'),
                        selected: numeric,
                        onSelected: (_) => setState(() => numeric = true),
                      ),
                      ChoiceChip(
                        label: const Text('Yes / No done'),
                        selected: !numeric,
                        onSelected: (_) => setState(() => numeric = false),
                      ),
                    ],
                  ),
                  padding: 5,
                ),
              ],
            ),
          ),
          if (numeric)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Text(
                    'Daily target & unit',
                    style: TextStyle(fontSize: 12),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Field(
                          'Target',
                          controller: target,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          validator: (v) {
                            final n = double.tryParse(v ?? '');
                            return n == null || !n.isFinite || n <= 0
                                ? 'Enter a positive target'
                                : null;
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Field(
                          'Unit',
                          controller: unit,
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter a unit'
                              : null,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final amount in [1500, 2000, 2500])
                        ActionChip(
                          label: Text(
                            '$amount mL',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            target.text = '$amount';
                            unit.text = 'mL';
                          },
                        ),
                    ],
                  ),
                ]),
              ),
            ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Repeat schedule',
                  size: 19,
                  subtitle: 'Habits compound with effortless consistency.',
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Semantics(
                        label: _weekdays[i],
                        child: InkWell(
                          borderRadius: BorderRadius.circular(24),
                          onTap: () => setState(
                            () =>
                                days.contains(i) ? days.remove(i) : days.add(i),
                          ),
                          child: Container(
                            width: 38,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: days.contains(i) ? H.green : H.sage,
                            ),
                            child: Text(
                              _weekdays[i][0],
                              style: TextStyle(
                                color: days.contains(i)
                                    ? Colors.white
                                    : H.green,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const Text(
                  'Aligned with your daily natural clock',
                  style: TextStyle(fontSize: 11, color: H.muted),
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: _roundIcon(Icons.notifications_active_outlined),
                  title: const Text(
                    'Gentle nudges',
                    style: TextStyle(fontSize: 15),
                  ),
                  subtitle: const Text(
                    'Optional reminder',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: reminder,
                  onChanged: (v) => setState(() => reminder = v),
                ),
                if (reminder)
                  _mintBox(
                    Row(
                      children: [
                        const Icon(Icons.schedule, size: 20),
                        const SizedBox(width: 10),
                        Expanded(child: Text('$time IST', style: H.serif(20))),
                        TextButton(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: const TimeOfDay(hour: 8, minute: 0),
                            );
                            if (picked != null && context.mounted) {
                              setState(() => time = picked.format(context));
                            }
                          },
                          child: const Text(
                            'Adjust time',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Text(
                  'Reminders appear while the app is open. Delivery is a local preview.',
                  style: TextStyle(fontSize: 11, color: H.muted),
                ),
              ]),
            ),
          ),
          _mintBox(
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/stitch_images/e4d3b7c71fadb307.png',
                    width: 64,
                    height: 72,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Heading(
                    'Mindful hydration',
                    size: 18,
                    subtitle: '“A small morning ritual, a moment of calm.”',
                  ),
                ),
              ],
            ),
          ),
          ActionButton('Save habit', icon: Icons.check, onPressed: save),
          ActionButton('Cancel', secondary: true, onPressed: widget.s.back),
        ]),
      ),
    ),
  );
}

class _HabitDetail extends StatelessWidget {
  const _HabitDetail(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) {
    final h = s.selectedHabit;
    return HealthShell(
      state: s,
      title: 'Habit details',
      section: 'Habits',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Heading(
            h.name,
            eyebrow: _isHydration(h) ? 'Hydration Ritual' : 'Daily Practice',
            subtitle: _isHydration(h)
                ? 'Daily hydration mindfulness · Indian metric standard (${h.unit})'
                : 'A steady rhythm, one day at a time.',
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isHydration(h) ? "Today's Intake" : "Today's progress",
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Badge('${(h.total / h.target * 100).round()}% reached'),
                  ],
                ),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: _number(h.total),
                        style: const TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: ' / ${_number(h.target)} ${h.unit}',
                        style: const TextStyle(fontSize: 14, color: H.muted),
                      ),
                    ],
                  ),
                ),
                LinearProgressIndicator(
                  value: (h.total / h.target).clamp(0, 1),
                  minHeight: 7,
                  backgroundColor: H.sage,
                  borderRadius: BorderRadius.circular(8),
                ),
                if (_isHydration(h) && !h.archived) ...[
                  const Text(
                    'Quick Log Increments',
                    style: TextStyle(fontSize: 12),
                  ),
                  Row(
                    children: [
                      for (final amount in [250, 500])
                        Expanded(
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: amount == 250 ? 8 : 0,
                            ),
                            child: OutlinedButton(
                              onPressed: () =>
                                  _addWater(s, h, amount.toDouble()),
                              child: Text(
                                '+ $amount mL',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (!h.archived)
                  ActionButton(
                    h.numeric
                        ? 'Update custom total'
                        : h.complete
                        ? 'Mark incomplete'
                        : 'Mark complete',
                    onPressed: () => _updateHabit(context, s, h),
                  ),
              ]),
            ),
          ),
          Panel(
            child: Row(
              children: [
                _roundIcon(Icons.eco_outlined),
                const SizedBox(width: 14),
                Expanded(
                  child: Heading(
                    '${h.streak}-day mindful streak',
                    size: 22,
                    subtitle: 'Quiet daily rhythm · Sample history',
                  ),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Weekly Cadence',
                  size: 22,
                  subtitle: '26 Oct – 1 Nov 2026 · Sample history',
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: i == 5 ? H.green : H.mint,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Text(
                                _weekdays[i].substring(0, 2),
                                style: TextStyle(
                                  fontSize: 9,
                                  color: i == 5 ? Colors.white : H.green,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${i == 6 ? 1 : 26 + i}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: i == 5 ? Colors.white : H.green,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Icon(
                                i == 6
                                    ? Icons.radio_button_unchecked
                                    : Icons.check_circle_outline,
                                size: 14,
                                color: i == 5 ? Colors.white : H.green,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Logged Activity',
                  size: 22,
                  subtitle: 'Past records in Indian Standard Time · Sample',
                ),
                for (var i = 0; i < 4; i++)
                  _mintBox(
                    Row(
                      children: [
                        Icon(i == 3 ? Icons.remove : Icons.check, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${1 + i} Nov · ${h.numeric ? '${_number(h.target * (i == 3 ? 0.875 : 1))} ${h.unit} logged' : 'Practice completed'}\n8:40 PM IST · Sample record',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ),
              ], space: 10),
            ),
          ),
          const Note(
            'A steady daily practice begins with a small, repeatable action.',
            icon: Icons.spa_outlined,
          ),
          ActionButton(
            'Edit habit parameters',
            secondary: true,
            icon: Icons.tune,
            onPressed: () => s.go('habit-edit'),
          ),
          ActionButton(
            h.archived ? 'Restore habit' : 'Archive habit',
            secondary: true,
            icon: Icons.archive_outlined,
            onPressed: () async {
              if (await confirm(
                context,
                h.archived ? 'Restore this habit?' : 'Archive this habit?',
                'Your past records stay available.',
                action: h.archived ? 'Restore' : 'Archive',
              )) {
                h.archived = !h.archived;
                s.changed();
              }
            },
          ),
        ]),
      ),
    );
  }
}

class _Catalog extends StatefulWidget {
  const _Catalog(this.s);
  final HealthState s;
  @override
  State<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<_Catalog> {
  String query = '', equipment = 'All', muscle = 'All', difficulty = 'All';
  bool trackedOnly = false;
  Widget chips(
    String label,
    List<String> options,
    String selected,
    ValueChanged<String> change,
  ) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(fontSize: 10, color: H.muted),
        ),
        const SizedBox(width: 8),
        ...options.map(
          (value) => Padding(
            padding: const EdgeInsets.only(right: 5),
            child: ChoiceChip(
              label: Text(value, style: const TextStyle(fontSize: 11)),
              selected: selected == value,
              onSelected: (_) => setState(() => change(value)),
            ),
          ),
        ),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final web = MediaQuery.sizeOf(context).width >= 1000;
    final matches =
        exercises
            .where(
              (e) =>
                  e.name.toLowerCase().contains(query.toLowerCase()) &&
                  (equipment == 'All' || e.equipment == equipment) &&
                  (muscle == 'All' || e.muscle == muscle) &&
                  (difficulty == 'All' || e.difficulty == difficulty) &&
                  (!trackedOnly || s.tracked.contains(e.id)),
            )
            .toList()
          ..sort(
            (a, b) => ['press', 'squat', 'plank', 'lunge']
                .indexOf(a.id)
                .compareTo(['press', 'squat', 'plank', 'lunge'].indexOf(b.id)),
          );
    final catalog = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search exercises, muscles, routines...',
            prefixIcon: Icon(Icons.search),
            fillColor: Colors.white,
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        chips(
          'Focus',
          ['All', 'Shoulders', 'Legs', 'Core'],
          muscle,
          (v) => muscle = v,
        ),
        chips(
          'Gear',
          ['All', 'Dumbbells', 'Bodyweight', 'Mat'],
          equipment,
          (v) => equipment = v,
        ),
        chips(
          'Pace',
          ['All', 'Beginner', 'Intermediate'],
          difficulty,
          (v) => difficulty = v,
        ),
        if (web)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Show tracked only',
              style: TextStyle(fontSize: 12),
            ),
            value: trackedOnly,
            onChanged: (v) => setState(() => trackedOnly = v!),
          ),
        if (!web)
          const Note(
            'Prana-Aligned Strength\nPrioritizing postural integrity and steady breathing. Tracked movements connect to your daily movement log.',
            icon: Icons.spa_outlined,
          ),
        if (matches.isEmpty)
          const Panel(
            child: Heading(
              'No movement found',
              size: 23,
              subtitle: 'Try another search or reset your filters.',
            ),
          ),
        LayoutBuilder(
          builder: (context, c) => Wrap(
            spacing: 16,
            runSpacing: 16,
            children: matches
                .map(
                  (e) => SizedBox(
                    width: web ? (c.maxWidth - 16) / 2 : c.maxWidth,
                    child: InkWell(
                      onTap: () {
                        s.selectedExerciseId = e.id;
                        web ? setState(() {}) : s.go('exercise-detail');
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Panel(
                        padding: 18,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _sourceIcon(e.id),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Heading(
                                    e.name,
                                    size: 19,
                                    subtitle: e.equipment,
                                  ),
                                ),
                                if (!web)
                                  const Icon(Icons.chevron_right, size: 17),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: [
                                Badge(e.muscle),
                                Badge(
                                  e.difficulty,
                                  color: e.difficulty == 'Intermediate'
                                      ? H.apricot
                                      : H.muted,
                                ),
                                Badge(
                                  s.tracked.contains(e.id)
                                      ? '• Tracking'
                                      : 'Explore',
                                ),
                              ],
                            ),
                            if (web) ...[
                              const SizedBox(height: 18),
                              Text(
                                e.tracking == 'duration'
                                    ? 'Duration in seconds'
                                    : e.tracking == 'load'
                                    ? 'Best load & reps · kg'
                                    : 'Repetitions',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: H.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        const Note(
          'Sattvic Cadence\nPrioritize steady form and allow time between sets.',
          icon: Icons.spa_outlined,
        ),
      ]),
    );
    return HealthShell(
      state: s,
      title: 'Exercise Library',
      section: 'Exercise',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Exercise Library',
            subtitle: 'Movement & Strength · Mindful Indian metrics',
          ),
          if (web)
            AdaptiveColumns(
              main: catalog,
              side: _ExerciseContent(s, compact: true),
              ratio: 2,
            )
          else
            catalog,
        ]),
      ),
    );
  }
}

class _ExerciseDetail extends StatelessWidget {
  const _ExerciseDetail(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) => HealthShell(
    state: s,
    title: 'Exercise Detail',
    section: 'Exercise',
    showBack: true,
    child: _ExerciseContent(s),
  );
}

class _ExerciseContent extends StatelessWidget {
  const _ExerciseContent(this.s, {this.compact = false});
  final HealthState s;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final e = s.selectedExercise;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        Panel(
          padding: 0,
          color: H.mint,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (e.id == 'press')
                _photo('31563a98160d2950', height: compact ? 230 : 280)
              else
                SizedBox(
                  height: 180,
                  child: Center(child: _sourceIcon(e.id, size: 110)),
                ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: gap([
                    Heading(e.name, eyebrow: 'Compound Strength', size: 24),
                    Wrap(
                      spacing: 7,
                      runSpacing: 7,
                      children: [
                        Badge(e.equipment),
                        Badge(e.difficulty),
                        Badge(e.muscle),
                      ],
                    ),
                    Panel(
                      padding: 12,
                      child: Text(
                        'Targeted Musculature\n${e.id == 'press' ? 'Anterior deltoids, triceps, trapezius' : e.muscle}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ], space: 12),
                ),
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Track Progress',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Active in strength metrics',
                  style: TextStyle(fontSize: 11),
                ),
                value: s.tracked.contains(e.id),
                onChanged: (v) => s.setTracked(e.id, v),
              ),
              _mintBox(
                Text(
                  'Tracked Metrics: ${e.tracking == 'duration'
                      ? 'Duration in seconds'
                      : e.tracking == 'load'
                      ? 'Load & Reps'
                      : 'Repetitions'}\nSets logged during active workouts feed directly into your progress charts.',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
        const Heading(
          'Execution Guide',
          size: 23,
          subtitle: 'Move with control and a comfortable range of motion.',
        ),
        ...List.generate(
          e.instructions.length,
          (i) => Panel(
            padding: 16,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: H.mint,
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    e.instructions[i],
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Note(
          'Form insight\nKeep your movement controlled and stop if you feel pain.',
          icon: Icons.spa_outlined,
        ),
        ActionButton(
          'Add to workout',
          icon: Icons.add,
          onPressed: () {
            s.addExerciseToWorkout(e.id);
            s.go('workout');
          },
        ),
      ]),
    );
  }
}

class _WorkoutEditor extends StatefulWidget {
  const _WorkoutEditor(this.s);
  final HealthState s;
  @override
  State<_WorkoutEditor> createState() => _WorkoutEditorState();
}

class _WorkoutEditorState extends State<_WorkoutEditor> {
  Timer? timer;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  String get elapsed {
    final duration = DateTime.now().difference(
      widget.s.workoutStarted ?? DateTime.now(),
    );
    return '${duration.inMinutes.toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';
  }

  Future<void> addExercise() async {
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Heading('Add an exercise', size: 25),
              const SizedBox(height: 16),
              ...exercises.map(
                (e) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.name),
                  subtitle: Text('${e.muscle} · ${e.equipment}'),
                  trailing: const Icon(Icons.add),
                  onTap: () => Navigator.pop(c, e.id),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (id != null) {
      widget.s.addExerciseToWorkout(id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final ids = s.draftSets.map((e) => e.exerciseId).toSet();
    return HealthShell(
      state: s,
      title: 'Your workout',
      section: 'Exercise',
      showBack: true,
      child: Form(
        key: form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: gap([
            const Heading(
              'Current Workout',
              size: 25,
              subtitle: 'Session in Indian Standard Time',
            ),
            Panel(
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    elapsed,
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Badge('IST Session'),
                  Badge(
                    '${s.draftSets.where((e) => e.completed).length} completed sets',
                  ),
                ],
              ),
            ),
            if (ids.isEmpty)
              const Panel(
                child: Heading(
                  'Start with a movement',
                  size: 23,
                  subtitle: 'Add an exercise to begin your workout.',
                ),
              ),
            ...ids.map((id) {
              final e = exerciseById(id);
              final sets = s.draftSets
                  .where((set) => set.exerciseId == id)
                  .toList();
              return Panel(
                padding: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (s.tracked.contains(id))
                      const Badge('• Tracked exercise'),
                    const SizedBox(height: 12),
                    Heading(
                      e.name,
                      size: 23,
                      subtitle: e.tracking == 'duration'
                          ? 'Duration in seconds'
                          : e.tracking == 'load'
                          ? 'Load in kg · repetitions'
                          : 'Repetitions',
                    ),
                    const SizedBox(height: 18),
                    ...List.generate(
                      sets.length,
                      (i) => _SetEditor(
                        key: ObjectKey(sets[i]),
                        set: sets[i],
                        index: i + 1,
                        onChanged: () {
                          s.changed();
                          setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: () {
                        s.draftSets.add(WorkoutSet(id));
                        s.changed();
                        setState(() {});
                      },
                      icon: const Icon(Icons.add, size: 17),
                      label: const Text('Add set'),
                    ),
                  ],
                ),
              );
            }),
            ActionButton(
              'Add exercise',
              secondary: true,
              icon: Icons.add,
              onPressed: addExercise,
            ),
            ActionButton(
              'Finish workout',
              icon: Icons.check,
              onPressed: () {
                if (!form.currentState!.validate()) return;
                if (!s.finishWorkout()) {
                  toast(context, 'Complete at least one set before finishing.');
                }
              },
            ),
            ActionButton(
              'Discard workout',
              secondary: true,
              onPressed: () async {
                if (await confirm(
                  context,
                  'Discard this workout?',
                  'Your unsaved sets and elapsed time will be removed.',
                  action: 'Discard',
                )) {
                  s.discardWorkout();
                }
              },
            ),
          ]),
        ),
      ),
    );
  }
}

class _SetEditor extends StatelessWidget {
  const _SetEditor({
    super.key,
    required this.set,
    required this.index,
    required this.onChanged,
  });
  final WorkoutSet set;
  final int index;
  final VoidCallback onChanged;
  Widget input(
    String label,
    String initial,
    bool decimal,
    ValueChanged<String> change,
  ) => Expanded(
    child: TextFormField(
      initialValue: initial,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(
        labelText: label,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 14,
        ),
      ),
      onChanged: change,
      validator: (v) {
        final n = decimal
            ? double.tryParse(v ?? '')
            : int.tryParse(v ?? '')?.toDouble();
        return n == null ||
                !n.isFinite ||
                n < (label == 'kg' ? 0 : 1) ||
                (!decimal && n % 1 != 0)
            ? 'Invalid'
            : null;
      },
    ),
  );
  @override
  Widget build(BuildContext context) {
    final e = exerciseById(set.exerciseId);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      decoration: BoxDecoration(
        color: set.completed ? H.mint : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 25,
            child: Text(
              '$index',
              style: const TextStyle(fontSize: 12, color: H.muted),
            ),
          ),
          if (e.tracking == 'load') ...[
            input(
              'kg',
              _number(set.load),
              true,
              (v) => set.load = double.tryParse(v) ?? -1,
            ),
            const SizedBox(width: 8),
          ],
          if (e.tracking == 'duration')
            input(
              'seconds',
              '${set.seconds}',
              false,
              (v) => set.seconds = int.tryParse(v) ?? 0,
            )
          else
            input(
              'reps',
              '${set.reps}',
              false,
              (v) => set.reps = int.tryParse(v) ?? 0,
            ),
          const SizedBox(width: 5),
          Checkbox(
            semanticLabel: 'Set $index complete',
            value: set.completed,
            onChanged: (v) {
              set.completed = v!;
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

class _WorkoutResult extends StatelessWidget {
  const _WorkoutResult(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) {
    final saved = s.route == 'workout-saved';
    final w = s.selectedWorkout;
    final ids = w.sets.map((set) => set.exerciseId).toSet();
    return HealthShell(
      state: s,
      title: saved ? 'Workout saved' : 'Workout details',
      section: 'Exercise',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          if (saved) ...[
            const SizedBox(height: 20),
            Center(
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: H.sage,
                  border: Border.all(color: H.green, width: 2),
                ),
                child: const Icon(Icons.check, size: 42, color: H.green),
              ),
            ),
            const Center(
              child: Heading(
                'Workout saved',
                subtitle: 'A focused practice completed in steady rhythm.',
              ),
            ),
          ],
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _roundIcon(Icons.schedule),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Heading(
                        '${w.minutes} mins',
                        size: 27,
                        eyebrow: 'Duration',
                      ),
                    ),
                    Expanded(
                      child: Text(
                        stamp(w.date),
                        textAlign: TextAlign.right,
                        style: const TextStyle(fontSize: 11, color: H.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                const Divider(),
                const SizedBox(height: 16),
                Text(
                  'COMPLETED FOCUS · ${ids.length} exercises',
                  style: const TextStyle(fontSize: 11, color: H.muted),
                ),
                ...ids.map(
                  (id) => Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(exerciseById(id).name, style: H.serif(22)),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            Badge(
                              '${w.sets.where((x) => x.exerciseId == id).length} sets',
                            ),
                            if (exerciseById(id).tracking == 'duration')
                              Badge(
                                '${w.sets.where((x) => x.exerciseId == id).fold<int>(0, (a, b) => a + b.seconds)} seconds',
                              )
                            else
                              Badge(
                                '${w.sets.where((x) => x.exerciseId == id).fold<int>(0, (a, b) => a + b.reps)} total reps',
                              ),
                          ],
                        ),
                        if (!saved)
                          ...w.sets
                              .where((x) => x.exerciseId == id)
                              .map(
                                (x) => Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Text(
                                    exerciseById(id).tracking == 'duration'
                                        ? '${x.seconds} seconds'
                                        : exerciseById(id).tracking == 'load'
                                        ? '${_number(x.load)} kg × ${x.reps} reps'
                                        : '${x.reps} reps',
                                  ),
                                ),
                              ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          _photo(
            'workout-saved',
            height: 120,
            title: 'Prana & Strength Aligned',
          ),
          const Note(
            'Your tracked exercise progress has been updated.\nThe completed sets are recorded in your progress charts.',
            icon: Icons.auto_awesome_outlined,
          ),
          ActionButton(
            'View progress',
            icon: Icons.trending_up,
            onPressed: () => s.go('tracked'),
          ),
          if (saved)
            ActionButton(
              'View workout',
              secondary: true,
              icon: Icons.history,
              onPressed: () => s.go('workout-detail'),
            ),
          ActionButton(
            'Back to Today',
            secondary: true,
            onPressed: () => s.go('today'),
          ),
        ]),
      ),
    );
  }
}
