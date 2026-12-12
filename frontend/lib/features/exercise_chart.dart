import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/connected_state.dart';
import '../core/ui.dart';

class ExercisePoint {
  const ExercisePoint(this.date, this.value);
  final DateTime date;
  final double value;
}

List<ExercisePoint> exercisePoints(Json exercise) {
  final metric = switch (exercise['tracking_type']) {
    'reps_load' => 'best_set_load_kg',
    'duration' => 'duration_seconds',
    _ => 'total_reps',
  };
  final points = <ExercisePoint>[];
  for (final row in objects(exercise['series'])) {
    final finished = DateTime.tryParse('${row['finished_at'] ?? ''}');
    final date =
        finished?.toUtc().add(const Duration(hours: 5, minutes: 30)) ??
        DateTime.tryParse('${row['local_date'] ?? row['date'] ?? ''}');
    final value = row[metric];
    if (date != null && value is num && value.isFinite && value >= 0) {
      points.add(ExercisePoint(date, value.toDouble()));
    }
  }
  return points..sort((a, b) => a.date.compareTo(b.date));
}

class ExerciseChart extends StatelessWidget {
  const ExerciseChart({super.key, required this.exercise});
  final Json exercise;
  @override
  Widget build(BuildContext context) {
    final points = exercisePoints(exercise);
    if (points.isEmpty) return const SizedBox.shrink();
    final label = switch (exercise['tracking_type']) {
      'reps_load' => 'Best set load · kg',
      'duration' => 'Total duration · seconds',
      _ => 'Total reps',
    };
    final maxValue = points.map((p) => p.value).reduce(math.max);
    return Semantics(
      label:
          '${exercise['name']} chart. $label. ${points.length} recorded workouts. '
          'First ${points.first.value}, latest ${points.last.value}. Detailed values below.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              maxValue.toStringAsFixed(
                maxValue == maxValue.roundToDouble() ? 0 : 1,
              ),
              style: const TextStyle(color: H.muted),
            ),
            SizedBox(
              height: 140,
              width: double.infinity,
              child: CustomPaint(
                painter: _ChartPainter(points, math.max(maxValue, 1)),
              ),
            ),
            const Text('0', style: TextStyle(color: H.muted)),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(dateKey(points.first.date)),
                if (points.length > 1) Text(dateKey(points.last.date)),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Completed workouts only · dates use IST',
              style: TextStyle(color: H.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.points, this.maximum);
  final List<ExercisePoint> points;
  final double maximum;
  @override
  void paint(Canvas canvas, Size size) {
    final area = Rect.fromLTWH(
      6,
      6,
      math.max(0, size.width - 12),
      math.max(0, size.height - 12),
    );
    final grid = Paint()
      ..color = H.muted.withValues(alpha: .2)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = area.top + area.height * i / 4;
      canvas.drawLine(Offset(area.left, y), Offset(area.right, y), grid);
    }
    final span = points.last.date.difference(points.first.date).inMilliseconds;
    final offsets = points
        .map(
          (p) => Offset(
            span == 0
                ? area.center.dx
                : area.left +
                      area.width *
                          p.date.difference(points.first.date).inMilliseconds /
                          span,
            area.bottom - area.height * p.value / maximum,
          ),
        )
        .toList();
    final ink = Paint()
      ..color = H.ink
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (final point in offsets.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, ink);
    ink.style = PaintingStyle.fill;
    for (final point in offsets) {
      canvas.drawCircle(point, 4, ink);
    }
  }

  @override
  bool shouldRepaint(covariant _ChartPainter oldDelegate) => true;
}
