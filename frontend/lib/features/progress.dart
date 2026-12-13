import 'dart:math' as math;

import 'package:flutter/material.dart' hide Badge;

import '../core/state.dart';
import '../core/ui.dart';

Widget? progressScreen(HealthState s) => switch (s.route) {
  'progress' => _Overview(s),
  'tracked' => _Tracked(s),
  'manage-tracked' => _ManageTracked(s),
  'generate-summary' => _GenerateSummary(s),
  'summary-preview' => _SummaryView(s, saved: false),
  'saved-summaries' => _SavedSummaries(s),
  'saved-summary' => _SummaryView(s, saved: true),
  _ => null,
};
const _weeks = ['26 Oct – 1 Nov 2026 · IST', '2 Nov – 8 Nov 2026 · IST'];
final _weights = Expando<double>('optional preview weight');
Widget _tabs(HealthState s, int selected) => Container(
  padding: const EdgeInsets.all(4),
  decoration: BoxDecoration(
    color: H.mint,
    borderRadius: BorderRadius.circular(30),
  ),
  child: Row(
    children: [
      for (var i = 0; i < 3; i++)
        Expanded(
          child: TextButton(
            style: TextButton.styleFrom(
              backgroundColor: selected == i ? H.green : Colors.transparent,
              foregroundColor: selected == i ? Colors.white : H.muted,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 9),
            ),
            onPressed: () =>
                s.go(['progress', 'tracked', 'generate-summary'][i]),
            child: Text(
              ['Overview', 'Tracked\nexercises', 'Summaries'][i],
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ),
        ),
    ],
  ),
);
Widget _soft(Widget child) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: H.mint,
    borderRadius: BorderRadius.circular(12),
  ),
  child: child,
);
Widget _reflection(String asset, String title, String text) => _soft(
  Row(
    children: [
      ClipOval(
        child: Image.asset(
          'assets/stitch_images/$asset.png',
          width: 64,
          height: 64,
          fit: BoxFit.cover,
        ),
      ),
      const SizedBox(width: 16),
      Expanded(child: Heading(text, eyebrow: title, size: 18)),
    ],
  ),
);
String _n(num v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1);

Widget _summaryTabs(HealthState s, bool saved) => Wrap(
  spacing: 8,
  children: [
    ChoiceChip(
      label: const Text('Generate'),
      selected: !saved,
      onSelected: (_) => s.go('generate-summary'),
    ),
    ChoiceChip(
      label: const Text('Saved'),
      selected: saved,
      onSelected: (_) => s.go('saved-summaries'),
    ),
  ],
);
Widget _stats(Summary v) => LayoutBuilder(
  builder: (context, c) {
    final cols = c.maxWidth > 700 ? 4 : 2;
    final width = (c.maxWidth - (cols - 1) * 12) / cols;
    final values = [
      '${v.habitPercent}%',
      '${v.activeDays}',
      '${v.workoutCount}',
      '${v.minutes}',
    ];
    final labels = [
      'Habit completion',
      'Active days',
      'Workouts',
      'Total duration',
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (var i = 0; i < 4; i++)
          SizedBox(
            width: width,
            child: Panel(
              padding: 16,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    labels[i],
                    style: const TextStyle(fontSize: 12, color: H.muted),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    values[i],
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (i == 0)
                    LinearProgressIndicator(
                      value: v.habitPercent / 100,
                      minHeight: 5,
                      backgroundColor: H.sage,
                      borderRadius: BorderRadius.circular(8),
                    )
                  else
                    Text(
                      i == 1
                          ? 'of 7 days'
                          : i == 2
                          ? 'sessions'
                          : 'mins',
                      style: const TextStyle(fontSize: 11, color: H.muted),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  },
);

List<Workout> _weekLogs(HealthState s, bool current) {
  final start = DateTime.utc(2026, current ? 11 : 10, current ? 2 : 26);
  final end = start.add(const Duration(days: 7));
  return s.workouts
      .where((w) => !w.date.isBefore(start) && w.date.isBefore(end))
      .toList();
}

class _Overview extends StatefulWidget {
  const _Overview(this.s);
  final HealthState s;
  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  bool current = false;
  Future<void> weight() async {
    final controller = TextEditingController(
      text: _weights[widget.s]?.toString() ?? '',
    );
    final form = GlobalKey<FormState>();
    final value = await showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Your weight', style: H.serif(24)),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Optional and private. Only you can see this value.'),
              const SizedBox(height: 16),
              Field(
                'Weight (kg)',
                controller: controller,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) {
                  final n = double.tryParse(v ?? '');
                  return n == null || !n.isFinite || n <= 0 || n > 500
                      ? 'Enter a weight between 0 and 500 kg'
                      : null;
                },
              ),
            ],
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
            child: const Text('Save weight'),
          ),
        ],
      ),
    );
    if (value != null) setState(() => _weights[widget.s] = value);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final logs = _weekLogs(s, current);
    final active = s.habits.where((h) => !h.archived).length;
    final percent = current
        ? (active == 0 ? 0 : s.completedHabits * 100 ~/ active)
        : 75;
    final minutes = logs.fold<int>(0, (a, w) => a + w.minutes);
    return HealthShell(
      state: s,
      title: 'Progress',
      section: 'Progress',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          _tabs(s, 0),
          const Heading(
            'Rhythm & cadence',
            eyebrow: 'Sadhana Cadence',
            subtitle: 'Calm reflection on daily vitality routines in Indian Standard Time.',
          ),
          Panel(
            padding: 16,
            child: DropdownButtonFormField<String>(
              initialValue: _weeks[current ? 1 : 0],
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.calendar_today_outlined, size: 18),
              ),
              items: _weeks
                  .map(
                    (w) => DropdownMenuItem(
                      value: w,
                      child: Text(w, style: const TextStyle(fontSize: 11)),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => current = v == _weeks[1]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Badge('Weekly Pillar Summary'),
                const Text(
                  'Habit Consistency',
                  style: TextStyle(fontSize: 12, color: H.muted),
                ),
                Text(
                  '$percent%',
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                LinearProgressIndicator(
                  value: percent / 100,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(8),
                  backgroundColor: H.sage,
                ),
                Row(
                  children: [
                    Expanded(
                      child: _soft(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Completed',
                              style: TextStyle(fontSize: 11),
                            ),
                            Text(
                              '${logs.length}',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Text(
                              'sessions',
                              style: TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _soft(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Duration',
                              style: TextStyle(fontSize: 11),
                            ),
                            Text(
                              '$minutes',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Text('mins', style: TextStyle(fontSize: 11)),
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
                  'Habit consistency cadence',
                  size: 23,
                  subtitle: 'Four daily anchors · Sample history',
                ),
                const Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  children: [
                    Badge('Morning walk'),
                    Badge('Water'),
                    Badge('Stretching'),
                    Badge('Reading'),
                  ],
                ),
                const SizedBox(
                  height: 185,
                  child: CustomPaint(
                    size: Size(double.infinity, 185),
                    painter: _GroupedHabitPainter(),
                  ),
                ),
                const Note(
                  'Historical habit chart is sample data. Today’s check-ins remain editable.',
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Workout cadence & duration',
                  size: 23,
                  subtitle: 'Sessions logged and active minutes',
                ),
                if (logs.isEmpty)
                  const Text('No workouts in this reporting window.'),
                ...logs.map(
                  (w) => InkWell(
                    onTap: () {
                      s.selectedWorkoutId = w.id;
                      s.go('workout-detail');
                    },
                    child: _soft(
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${w.date.day} ${w.date.month == 10 ? 'Oct' : 'Nov'} · ${w.sets.length} sets',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          Text(
                            '${w.minutes} mins',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(Icons.chevron_right, size: 16),
                        ],
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading('Body weight log', size: 23),
                const Badge('Optional · Indian metric kg'),
                Text(
                  _weights[s] == null
                      ? 'Not recorded'
                      : '${_weights[s]!.toStringAsFixed(1)} kg',
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Text(
                  'Private and never shared with peers.',
                  style: TextStyle(fontSize: 12, color: H.muted),
                ),
                ActionButton(
                  'Log weight in kg',
                  secondary: true,
                  icon: Icons.add,
                  onPressed: weight,
                ),
              ]),
            ),
          ),
          const Note(
            'Longevity Note\nA steady, sustainable practice can fit your own pace.',
            icon: Icons.spa_outlined,
          ),
        ]),
      ),
    );
  }
}

class _GroupedHabitPainter extends CustomPainter {
  const _GroupedHabitPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final colors = [
      H.green,
      H.green.withValues(alpha: .65),
      H.green.withValues(alpha: .35),
      H.apricot,
    ];
    final w = size.width / 4;
    for (var group = 0; group < 4; group++) {
      for (var bar = 0; bar < 4; bar++) {
        final height = [110.0, 96.0, 84.0, 72.0][bar] + group * 3;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              group * w + 8 + bar * (w - 16) / 4,
              145 - height,
              (w - 22) / 4,
              height,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = colors[bar],
        );
      }
      _drawText(
        canvas,
        'Week ${40 + group}',
        Offset(group * w + w / 2, 157),
        size: 9,
        center: true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GroupedHabitPainter oldDelegate) => false;
}

void _drawText(
  Canvas canvas,
  String text,
  Offset at, {
  double size = 10,
  Color color = H.muted,
  bool center = false,
}) {
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontFamily: 'DM Sans', fontSize: size, color: color),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(canvas, center ? Offset(at.dx - p.width / 2, at.dy) : at);
}

enum _PlotMetric { load, duration, reps }

class _ExercisePlot extends StatelessWidget {
  const _ExercisePlot({
    required this.values,
    required this.labels,
    required this.metric,
    this.reps,
  });
  final List<double> values;
  final List<String> labels;
  final _PlotMetric metric;
  final List<int>? reps;
  @override
  Widget build(BuildContext context) => Semantics(
    label: metric == _PlotMetric.load
        ? 'Best load in kg with reps by workout'
        : metric == _PlotMetric.duration
        ? 'Total duration in seconds per workout'
        : 'Total repetitions per workout',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(switch (metric) {
          _PlotMetric.load => 'Load · kg',
          _PlotMetric.duration => 'Duration · seconds',
          _PlotMetric.reps => 'Repetitions · reps',
        }, style: const TextStyle(fontSize: 11, color: H.muted)),
        SizedBox(
          height: 245,
          width: double.infinity,
          child: CustomPaint(
            painter: _ExercisePlotPainter(values, labels, metric, reps),
          ),
        ),
      ],
    ),
  );
}

class _ExercisePlotPainter extends CustomPainter {
  _ExercisePlotPainter(this.values, this.labels, this.metric, this.reps);
  final List<double> values;
  final List<String> labels;
  final _PlotMetric metric;
  final List<int>? reps;
  @override
  void paint(Canvas c, Size size) {
    if (values.isEmpty) return;
    final max = math.max(1.0, values.reduce(math.max) * 1.25);
    final left = metric == _PlotMetric.reps ? 55.0 : 40.0;
    final unit = switch (metric) {
      _PlotMetric.load => 'kg',
      _PlotMetric.duration => 's',
      _PlotMetric.reps => 'reps',
    };
    final right = size.width - 16;
    const top = 25.0;
    const bottom = 198.0;
    final span = right - left;
    for (var i = 0; i <= 4; i++) {
      final y = bottom - (bottom - top) * i / 4;
      final p = Paint()
        ..color = H.line
        ..strokeWidth = 1;
      for (double x = left; x < right; x += 6) {
        c.drawLine(Offset(x, y), Offset(math.min(x + 3, right), y), p);
      }
      _drawText(c, '${_n(max * i / 4)} $unit', Offset(0, y - 5), size: 8);
    }
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? left + span / 2
          : left + span * i / (values.length - 1);
      final y = bottom - (bottom - top) * values[i] / max;
      points.add(Offset(x, y));
      _drawText(c, labels[i], Offset(x, 216), size: 8, center: true);
    }
    if (metric == _PlotMetric.load) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      c.drawPath(
        path,
        Paint()
          ..color = H.green
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      for (var i = 0; i < points.length; i++) {
        c.drawCircle(points[i], 4, Paint()..color = H.paper);
        c.drawCircle(
          points[i],
          4,
          Paint()
            ..color = H.green
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
        _drawText(
          c,
          '${_n(values[i])}kg${reps == null ? '' : ' · ${reps![i]}r'}',
          Offset(points[i].dx, points[i].dy - 20),
          size: 8,
          center: true,
        );
      }
    } else {
      for (var i = 0; i < points.length; i++) {
        final width = math.min(30.0, span / (values.length * 1.8));
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              points[i].dx - width / 2,
              points[i].dy,
              width,
              bottom - points[i].dy,
            ),
            const Radius.circular(5),
          ),
          Paint()
            ..color = i == points.length - 1
                ? H.green
                : H.green.withValues(alpha: .3),
        );
        _drawText(
          c,
          '${_n(values[i])} $unit',
          Offset(points[i].dx, points[i].dy - 18),
          size: 9,
          center: true,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ExercisePlotPainter old) => true;
}

class _Tracked extends StatelessWidget {
  const _Tracked(this.s);
  final HealthState s;
  Widget chart(String id) {
    final e = exerciseById(id);
    final records =
        s.workouts.where((w) => w.sets.any((x) => x.exerciseId == id)).toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    final recent = records.length > 5
        ? records.sublist(records.length - 5)
        : records;
    final values = <double>[];
    final reps = <int>[];
    for (final w in recent) {
      final sets = w.sets.where((x) => x.exerciseId == id).toList();
      if (e.tracking == 'duration') {
        values.add(sets.fold<double>(0, (a, x) => a + x.seconds));
      } else if (e.tracking == 'load') {
        sets.sort(
          (a, b) => a.load == b.load
              ? b.reps.compareTo(a.reps)
              : b.load.compareTo(a.load),
        );
        values.add(sets.first.load);
        reps.add(sets.first.reps);
      } else {
        values.add(sets.fold<double>(0, (a, x) => a + x.reps));
      }
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Heading(
            e.name,
            size: 23,
            subtitle: e.tracking == 'load'
                ? 'Best set load in kg over time, with reps at that load'
                : e.tracking == 'duration'
                ? 'Total duration per workout in seconds'
                : 'Total repetitions per workout',
          ),
          Badge(
            e.tracking == 'duration'
                ? 'Core · Endurance'
                : e.tracking == 'load'
                ? 'Strength · Load & Reps'
                : 'Strength · Repetitions',
          ),
          if (values.isNotEmpty) ...[
            Badge(
              '${e.tracking == 'duration' ? 'Personal Best' : 'Current Best'}: ${_n(values.reduce(math.max))} ${e.tracking == 'duration'
                  ? 'sec'
                  : e.tracking == 'load'
                  ? 'kg'
                  : 'reps'}',
            ),
            _ExercisePlot(
              values: values,
              labels: recent
                  .map(
                    (w) =>
                        '${w.date.day} ${w.date.month == 10 ? 'Oct' : 'Nov'}',
                  )
                  .toList(),
              metric: switch (e.tracking) {
                'load' => _PlotMetric.load,
                'duration' => _PlotMetric.duration,
                _ => _PlotMetric.reps,
              },
              reps: e.tracking == 'load' ? reps : null,
            ),
            TextButton(
              onPressed: () {
                s.selectedWorkoutId = recent.last.id;
                s.go('workout-detail');
              },
              child: Text(
                'View ${records.length} logged workout records  →',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ] else
            const Note(
              'Complete a workout with this exercise to see your first record.',
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = s.tracked.map(chart).toList();
    final web = MediaQuery.sizeOf(context).width >= 1000;
    return HealthShell(
      state: s,
      title: 'Progress',
      section: 'Progress',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          _tabs(s, 1),
          Heading(
            web ? 'Progress & Movement Analytics' : 'Tracked movement metrics',
            subtitle: 'Biomechanical load & isometric records',
          ),
          ActionButton(
            'Manage tracked exercises',
            secondary: true,
            icon: Icons.tune,
            onPressed: () => s.go('manage-tracked'),
          ),
          const Badge('Completed workout history · IST'),
          if (cards.isEmpty)
            const Note('Choose exercises to track their progress.'),
          LayoutBuilder(
            builder: (context, c) => Wrap(
              spacing: 20,
              runSpacing: 20,
              children: cards
                  .map(
                    (card) => SizedBox(
                      width: web ? (c.maxWidth - 20) / 2 : c.maxWidth,
                      child: card,
                    ),
                  )
                  .toList(),
            ),
          ),
          if (web)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Heading(
                    'Workout History Log',
                    size: 25,
                    subtitle: 'Completed loads, set compositions, and time records in IST.',
                  ),
                  ...s.workouts.reversed.map(
                    (w) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        stamp(w.date),
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        w.sets
                            .map(
                              (x) =>
                                  '${exerciseById(x.exerciseId).name}: ${switch (exerciseById(x.exerciseId).tracking) {
                                    'duration' => '${x.seconds} seconds',
                                    'load' => '${_n(x.load)} kg × ${x.reps} reps',
                                    _ => '${x.reps} reps',
                                  }}',
                            )
                            .join(' · '),
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: TextButton(
                        onPressed: () {
                          s.selectedWorkoutId = w.id;
                          s.go('workout-detail');
                        },
                        child: const Text('View workout'),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          const Note(
            'Separate metric tracking keeps load progression and duration records clear and easy to compare.',
            icon: Icons.insights_outlined,
          ),
        ]),
      ),
    );
  }
}

class _ManageTracked extends StatefulWidget {
  const _ManageTracked(this.s);
  final HealthState s;
  @override
  State<_ManageTracked> createState() => _ManageTrackedState();
}

class _ManageTrackedState extends State<_ManageTracked> {
  late Set<String> selected;
  String query = '';
  @override
  void initState() {
    super.initState();
    selected = {...widget.s.tracked};
  }

  @override
  Widget build(BuildContext context) => HealthShell(
    state: widget.s,
    title: 'Manage Tracked Exercises',
    section: 'Progress',
    showBack: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        const Heading(
          'Customize your metrics',
          eyebrow: 'Active Focus',
          subtitle:
              'Choose which movements appear on your daily progress dashboard.',
        ),
        const Note(
          'Your archives remain intact\nRemoving a selection keeps your workout history. You can re-enable tracking at any time.',
          icon: Icons.shield_outlined,
        ),
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search exercises to track',
            prefixIcon: Icon(Icons.search),
            fillColor: Colors.white,
          ),
          onChanged: (v) => setState(() => query = v),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Curated Movements · ${selected.length} of 4',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => selected = {'press', 'plank'}),
              child: const Text(
                'Restore default',
                style: TextStyle(fontSize: 11),
              ),
            ),
          ],
        ),
        ...exercises
            .where((e) => e.name.toLowerCase().contains(query.toLowerCase()))
            .map(
              (e) => Panel(
                padding: 14,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    e.name,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '${e.equipment} · ${e.muscle}\n${e.tracking == 'duration'
                        ? 'Total duration in seconds'
                        : e.tracking == 'load'
                        ? 'Best set load & reps'
                        : 'Total repetitions'}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  value: selected.contains(e.id),
                  onChanged: (v) => setState(
                    () => v! ? selected.add(e.id) : selected.remove(e.id),
                  ),
                ),
              ),
            ),
        const Note(
          'Balanced mindfulness: keep the movements that matter to you in focus.',
          icon: Icons.spa_outlined,
        ),
        ActionButton(
          'Save selection',
          icon: Icons.done_all,
          onPressed: () {
            widget.s.tracked
              ..clear()
              ..addAll(selected);
            widget.s.go('tracked');
          },
        ),
        ActionButton('Cancel', secondary: true, onPressed: widget.s.back),
      ]),
    ),
  );
}

class _GenerateSummary extends StatefulWidget {
  const _GenerateSummary(this.s);
  final HealthState s;
  @override
  State<_GenerateSummary> createState() => _GenerateSummaryState();
}

class _GenerateSummaryState extends State<_GenerateSummary> {
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final web = MediaQuery.sizeOf(context).width >= 1000;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        Panel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CircleAvatar(
                backgroundColor: H.mint,
                child: Icon(Icons.auto_awesome_outlined, color: H.green),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Heading(
                  'Generate a summary whenever you want to review your week',
                  size: 23,
                  subtitle: 'Synthesizes your logged workouts, tracked exercise progression, and habit adherence on request. Summaries are never automatically finalized.',
                ),
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              const Text(
                'Select reporting week',
                style: TextStyle(fontSize: 12),
              ),
              DropdownButtonFormField<String>(
                initialValue: s.summaryWeek,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                ),
                items: _weeks
                    .map(
                      (w) => DropdownMenuItem(
                        value: w,
                        child: Text(w, style: const TextStyle(fontSize: 11)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => s.summaryWeek = v!),
              ),
              const Text(
                'Recent spans',
                style: TextStyle(fontSize: 12, color: H.muted),
              ),
              ..._weeks.map(
                (w) => SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: w == s.summaryWeek ? H.green : H.mint,
                      foregroundColor: w == s.summaryWeek
                          ? Colors.white
                          : H.green,
                    ),
                    onPressed: () => setState(() => s.summaryWeek = w),
                    child: Text(w, style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ),
            ]),
          ),
        ),
        _reflection(
          '7ee408763f105507',
          'Mindful Pacing',
          '“Observe the rhythm of your energy without rushing toward conclusions.”',
        ),
        const Note(
          'Unrushed practice: reviewing past weeks allows you to observe consistency without day-to-day fluctuations.',
          icon: Icons.eco_outlined,
        ),
        ActionButton('Generate summary', onPressed: s.generateSummary),
      ]),
    );
    return HealthShell(
      state: s,
      title: 'Progress',
      section: 'Progress',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          _tabs(s, 2),
          _summaryTabs(s, false),
          const Heading(
            'Weekly cadence synthesis',
            subtitle: 'Reflect on your movement, hydration, and habit balance.',
          ),
          if (web)
            AdaptiveColumns(main: main, side: _snapshotList(s))
          else
            main,
        ]),
      ),
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView(this.s, {required this.saved});
  final HealthState s;
  final bool saved;
  @override
  Widget build(BuildContext context) {
    final v = saved ? s.selectedSummary : s.preview;
    if (v == null) {
      return HealthShell(
        state: s,
        title: 'Summary Preview',
        section: 'Progress',
        showBack: true,
        child: ActionButton(
          'Choose a week',
          onPressed: () => s.go('generate-summary'),
        ),
      );
    }
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        if (saved) ...[
          const Badge('Saved Snapshot'),
          const Note(
            'Immutable Historical Record\nThis snapshot does not change when historical logs are amended.',
            icon: Icons.lock_outline,
          ),
        ],
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              Badge(saved ? 'Reporting Window' : 'Unsaved preview'),
              Text(v.week, style: H.serif(21)),
              Text(
                'Generated ${stamp(v.generatedAt)}',
                style: const TextStyle(fontSize: 11, color: H.muted),
              ),
              if (v.savedAt != null)
                Text(
                  'Saved ${stamp(v.savedAt!)}',
                  style: const TextStyle(fontSize: 11, color: H.muted),
                ),
            ], space: 10),
          ),
        ),
        if (saved)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 140,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'assets/stitch_images/5e06c504a07e2b9e.png',
                    fit: BoxFit.cover,
                  ),
                  Container(color: H.green.withValues(alpha: .7)),
                  Positioned(
                    left: 20,
                    bottom: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'WEEKLY VITALITY',
                          style: TextStyle(color: H.mint, fontSize: 10),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Sustained Rhythm',
                          style: H.serif(24, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Panel(
            color: H.green,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'WEEKLY HARMONY',
                  style: TextStyle(
                    color: H.mint,
                    fontSize: 10,
                    letterSpacing: .7,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Gentle momentum in rhythm',
                  style: H.serif(24, color: Colors.white),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Balanced routine across mornings with steady physical grounding.',
                  style: TextStyle(color: H.mint, fontSize: 13),
                ),
              ],
            ),
          ),
        if (saved) const Heading('Vitality Totals', size: 24),
        _stats(v),
        Heading(
          saved ? 'Tracked Exercises' : 'Tracked exercise progression',
          size: 23,
        ),
        if (v.metrics.isEmpty)
          const Note('No exercises selected for tracking.'),
        ...v.metrics.entries.map(
          (entry) => Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Row(
                  children: [
                    const CircleAvatar(
                      radius: 18,
                      backgroundColor: H.mint,
                      child: Icon(Icons.fitness_center, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        entry.key,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (saved)
                      const Icon(Icons.lock_outline, size: 15, color: H.muted),
                  ],
                ),
                _soft(
                  Text(
                    entry.value,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ], space: 14),
            ),
          ),
        ),
        if (!saved) ...[
          const Heading(
            'Previous week comparison',
            size: 23,
            subtitle: 'Sample comparison · illustrative only',
          ),
          Panel(
            child: Column(
              children: [
                for (final item in [
                  'Habit consistency · 65% previous week',
                  'Workouts & Time · 2 sessions, 80 mins',
                  'Active movement days · 4 previous week',
                ])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.insights_outlined, size: 20),
                    title: Text(item, style: const TextStyle(fontSize: 12)),
                  ),
              ],
            ),
          ),
        ],
        Note(
          saved
              ? 'This saved version does not change when your logs are edited. Generate an updated summary to capture new activity.'
              : 'Saving keeps this version for later review and creates an immutable snapshot of your recorded week.',
          icon: Icons.lock_clock_outlined,
        ),
        if (!saved)
          ActionButton(
            'Save summary',
            icon: Icons.check,
            onPressed: s.saveSummary,
          )
        else
          ActionButton(
            'Generate updated summary',
            icon: Icons.refresh,
            onPressed: () {
              s.summaryWeek = v.week;
              s.go('generate-summary');
            },
          ),
        ActionButton(
          saved ? 'Back to saved list' : 'Discard preview',
          secondary: true,
          onPressed: () {
            if (!saved) {
              s.preview = null;
              s.go('generate-summary');
            } else {
              s.go('saved-summaries');
            }
          },
        ),
      ]),
    );
    return HealthShell(
      state: s,
      title: saved ? 'Saved Snapshot' : 'Summary Preview',
      section: 'Progress',
      showBack: true,
      child: MediaQuery.sizeOf(context).width >= 1000
          ? AdaptiveColumns(main: body, side: _snapshotList(s))
          : body,
    );
  }
}

Widget _snapshotList(HealthState s) {
  final list = [...s.summaries]
    ..sort((a, b) => b.savedAt!.compareTo(a.savedAt!));
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: gap([
      Heading(
        'Saved Snapshots (${list.length})',
        size: 24,
        subtitle: 'Immutable records · multiple versions stay separate.',
      ),
      if (list.isEmpty)
        const Note('Generate and save your first weekly snapshot.'),
      ...list.map(
        (v) => Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              const Badge('Saved snapshot'),
              Heading(v.week, size: 20),
              Text(
                'Generated ${stamp(v.generatedAt)}\nSaved ${stamp(v.savedAt!)}',
                style: const TextStyle(fontSize: 11, color: H.muted),
              ),
              _soft(
                Text(
                  '${v.habitPercent}% Habits · ${v.workoutCount} Workouts\n${v.minutes} mins · ${v.activeDays} active days',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () {
                  s.selectedSummaryId = v.id;
                  s.go('saved-summary');
                },
                child: const Text(
                  'Open snapshot detail  →',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ], space: 12),
          ),
        ),
      ),
    ]),
  );
}

class _SavedSummaries extends StatelessWidget {
  const _SavedSummaries(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) => HealthShell(
    state: s,
    title: 'Progress',
    section: 'Progress',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        _tabs(s, 2),
        _summaryTabs(s, true),
        const Heading(
          'Weekly cadence synthesis',
          subtitle: 'Reflect on your movement, hydration, and habit balance.',
        ),
        _snapshotList(s),
      ]),
    ),
  );
}
