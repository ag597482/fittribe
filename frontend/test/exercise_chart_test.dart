import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/features/exercise_chart.dart';

void main() {
  test(
    'chart orders dates and selects correct metrics without false zeroes',
    () {
      final points = exercisePoints({
        'tracking_type': 'reps_load',
        'series': [
          {'local_date': '2026-12-12', 'best_set_load_kg': 12.5},
          {'local_date': '2026-12-10', 'best_set_load_kg': 10},
          {'local_date': '2026-12-11', 'total_reps': 40},
        ],
      });
      expect(points.map((p) => p.value), [10, 12.5]);
      expect(points.last.date.difference(points.first.date).inDays, 2);
      expect(
        exercisePoints({
          'tracking_type': 'duration',
          'series': [
            {'local_date': '2026-12-12', 'duration_seconds': 45},
          ],
        }).single.value,
        45,
      );
      expect(
        exercisePoints({
          'tracking_type': 'reps_only',
          'series': [
            {'local_date': '2026-12-12', 'total_reps': 30},
          ],
        }).single.value,
        30,
      );
    },
  );
  for (final count in [0, 1, 3]) {
    testWidgets('empty, single and flat chart count=$count', (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExerciseChart(
              exercise: {
                'name': 'Push-up',
                'tracking_type': 'reps_only',
                'series': List.generate(
                  count,
                  (i) => {'local_date': '2026-12-${10 + i}', 'total_reps': 10},
                ),
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (count > 0) expect(find.text('Total reps'), findsOneWidget);
    });
  }
}
