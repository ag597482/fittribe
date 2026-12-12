import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

import 'package:in_health_frontend/features/exercise_artwork.dart';

import 'connected_state_test.dart' show defaults;
import 'connected_ui_test.dart' show app;

void main() {
  test(
    'MVP refresh omits deferred API calls and blocks deferred navigation',
    () async {
      final paths = <String>[];
      final s =
          ConnectedState(
              store: MemoryStore(),
              api: HealthApi(
                DeviceConfig('https://test.example'),
                client: MockClient((r) async {
                  paths.add(r.url.path);
                  return defaults(r);
                }),
              ),
            )
            ..signedIn = true
            ..loading = false;
      addTearDown(s.dispose);
      await s.refresh();
      expect(paths.any((p) => p.contains('peer')), isFalse);
      s.go('peers');
      expect(s.route, isNot('peers'));
      s.admin = true;
      await s.refresh();
      expect(
        paths.any(
          (p) => p.contains('image-generations') || p.contains('reports'),
        ),
        isFalse,
      );
      s.go('admin-jobs');
      expect(s.route, isNot('admin-jobs'));
    },
  );
  test(
    'history lists completed workouts newest first regardless of UUID order',
    () {
      final s = ConnectedState(store: MemoryStore());
      addTearDown(s.dispose);
      s.workoutRows = [
        {
          'id': 'a',
          'status': 'completed',
          'finished_at': '2026-12-10T10:00:00Z',
        },
        {'id': 'c', 'status': 'draft', 'finished_at': null},
        {
          'id': 'b',
          'status': 'completed',
          'finished_at': '2026-12-12T10:00:00Z',
        },
      ];
      expect(s.completedWorkouts.map((w) => w['id']), ['b', 'a']);
    },
  );
  for (final width in [320.0, 1440.0]) {
    testWidgets('bundled exercise artwork, search and instructions at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = ConnectedState(store: MemoryStore())
        ..signedIn = true
        ..loading = false
        ..route = 'exercises';
      addTearDown(s.dispose);
      s.catalog = [
        {
          'id': 'p',
          'name': 'Push-up',
          'illustration_key': 'push-up',
          'difficulty': 'intermediate',
          'tracking_type': 'reps_only',
          'instructions': 'Move with control.',
          'muscle_codes': ['chest'],
          'equipment_codes': ['bodyweight'],
        },
        {
          'id': 's',
          'name': 'Squat',
          'illustration_key': 'bodyweight-squat',
          'difficulty': 'beginner',
          'tracking_type': 'reps_only',
          'instructions': 'Stand tall.',
          'muscle_codes': ['legs'],
          'equipment_codes': ['bodyweight'],
        },
      ];
      await tester.pumpWidget(app(s));
      await tester.pumpAndSettle();
      expect(find.byType(ExerciseArtwork), findsNWidgets(2));
      await tester.enterText(find.byType(TextField), 'Push');
      await tester.pumpAndSettle();
      expect(find.text('Squat'), findsNothing);
      await tester.ensureVisible(find.text('Push-up'));
      await tester.tap(find.text('Push-up'));
      await tester.pumpAndSettle();
      expect(find.text('Move with control.'), findsOneWidget);
      expect(find.text('Start workout'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  for (final admin in [false, true]) {
    testWidgets('MVP navigation hides deferred features admin=$admin', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = ConnectedState(store: MemoryStore())
        ..signedIn = true
        ..loading = false
        ..admin = admin
        ..route = admin ? 'admin-catalog' : 'today';
      addTearDown(s.dispose);
      await tester.pumpWidget(app(s));
      await tester.pumpAndSettle();
      expect(find.text('Peers'), findsNothing);
      expect(find.text('Image jobs'), findsNothing);
      expect(find.text('Reports'), findsNothing);
      expect(find.text(admin ? 'Users' : 'Habits'), findsWidgets);
    });
  }
}
