import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/state.dart';
import 'package:in_health_frontend/core/ui.dart';
import 'package:in_health_frontend/features/activity.dart';
import 'package:in_health_frontend/features/progress.dart';
import 'package:in_health_frontend/features/community.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'DM Sans',
    )..addFont(rootBundle.load('assets/fonts/dm-sans.ttf'))).load();
    await (FontLoader(
      'Noto Serif',
    )..addFont(rootBundle.load('assets/fonts/noto-serif.ttf'))).load();
  });
  for (final width in [320.0, 1440.0]) {
    testWidgets('user routes stay readable at $width pixels', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = HealthState.preview()..enterPreview();
      s.startWorkout();
      s.generateSummary();
      for (final route in [
        'today',
        'habits',
        'habit-add',
        'habit-edit',
        'habit-detail',
        'exercises',
        'exercise-detail',
        'workout',
        'workout-saved',
        'workout-detail',
        'progress',
        'tracked',
        'manage-tracked',
        'generate-summary',
        'summary-preview',
        'saved-summaries',
        'saved-summary',
        'peers',
        'invite-peer',
        'sharing',
        'peer-progress',
        'settings',
        'reminders',
        'change-password',
        'privacy',
      ]) {
        s.route = route;
        await tester.pumpWidget(
          MaterialApp(
            theme: H.theme,
            home: activityScreen(s) ?? progressScreen(s) ?? communityScreen(s)!,
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: route);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'sharing requires Save and starts with all three permissions off',
    (tester) async {
      final s = HealthState.preview()..enterPreview();
      s.route = 'sharing';
      await tester.pumpWidget(
        MaterialApp(theme: H.theme, home: communityScreen(s)),
      );
      expect(s.selectedPeer.sharing, [false, false, false]);
      await tester.tap(find.byType(Switch).first);
      await tester.pump();
      expect(s.selectedPeer.sharing, [false, false, false]);
      await tester.ensureVisible(find.text('Save sharing preferences'));
      await tester.tap(find.text('Save sharing preferences'));
      expect(s.selectedPeer.sharing, [true, false, false]);
    },
  );
  testWidgets('workout rejects invalid sets and saves completed sets only', (
    tester,
  ) async {
    final s = HealthState.preview()..enterPreview();
    s.startWorkout();
    await tester.pumpWidget(
      MaterialApp(
        theme: H.theme,
        home: ListenableBuilder(
          listenable: s,
          builder: (_, _) => activityScreen(s)!,
        ),
      ),
    );
    await tester.ensureVisible(find.text('Finish workout'));
    await tester.tap(find.text('Finish workout'));
    await tester.pump();
    expect(s.route, 'workout');
    expect(s.workouts.length, 3);
    final fields = find.byType(TextFormField);
    await tester.ensureVisible(fields.at(1));
    await tester.enterText(fields.at(1), '-2');
    await tester.pump();
    await tester.ensureVisible(find.byType(Checkbox).first);
    await tester.pump();
    await tester.tap(find.byType(Checkbox).first);
    await tester.ensureVisible(find.text('Finish workout'));
    await tester.tap(find.text('Finish workout'));
    await tester.pump();
    expect(s.workouts.length, 3);
    for (final invalid in ['10.0', '1e2']) {
      await tester.ensureVisible(fields.at(1));
      await tester.enterText(fields.at(1), invalid);
      await tester.ensureVisible(find.text('Finish workout'));
      await tester.tap(find.text('Finish workout'));
      await tester.pump();
      expect(s.workouts.length, 3, reason: invalid);
    }
    await tester.ensureVisible(fields.at(1));
    await tester.enterText(fields.at(1), '12');
    await tester.ensureVisible(find.text('Finish workout'));
    await tester.tap(find.text('Finish workout'));
    await tester.pump();
    expect(s.route, 'workout-saved');
    expect(s.workouts.last.sets.length, 1);
    expect(s.workouts.last.sets.single.reps, 12);
    expect(s.draftSets, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'invitation validates invalid and expired codes before connecting',
    (tester) async {
      final s = HealthState.preview()..enterPreview();
      s.route = 'invite-peer';
      await tester.pumpWidget(
        MaterialApp(
          theme: H.theme,
          home: ListenableBuilder(
            listenable: s,
            builder: (_, _) => communityScreen(s)!,
          ),
        ),
      );
      final input = find.byType(TextFormField);
      await tester.ensureVisible(input);
      await tester.enterText(input, 'EXPIRED');
      await tester.ensureVisible(find.text('Accept invitation'));
      await tester.tap(find.text('Accept invitation'));
      await tester.pump();
      expect(find.text('This invitation has expired'), findsOneWidget);
      expect(s.peers.length, 3);
      await tester.enterText(input, 'NISHA26');
      await tester.ensureVisible(find.text('Accept invitation'));
      await tester.tap(find.text('Accept invitation'));
      await tester.pump();
      expect(s.route, 'sharing');
      expect(s.selectedPeer.name, 'Nisha');
      expect(s.selectedPeer.sharing, [false, false, false]);
    },
  );
  testWidgets('Today preserves the original Stitch long-scroll sections', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 892);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await (FontLoader(
      'DM Sans',
    )..addFont(rootBundle.load('assets/fonts/dm-sans.ttf'))).load();
    await (FontLoader(
      'Noto Serif',
    )..addFont(rootBundle.load('assets/fonts/noto-serif.ttf'))).load();
    final s = HealthState.preview()..enterPreview();
    await tester.pumpWidget(
      MaterialApp(theme: H.theme, home: activityScreen(s)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    for (final section in [
      'Daily Balance',
      "Today's Anchors",
      'Gentle Strength & Core',
      '“Sthira sukham asanam”',
      'Review saved summaries',
    ]) {
      expect(find.text(section), findsOneWidget);
    }
    expect(
      tester.getTopLeft(find.text('Review saved summaries')).dy,
      greaterThan(818),
    );
    await tester.ensureVisible(find.text('Start workout'));
    expect(find.text('Start workout').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Review saved summaries'));
    expect(find.text('Review saved summaries').hitTestable(), findsOneWidget);
    expect(find.text('1.2 / 2 L'), findsOneWidget);
  });
  for (final width in [320.0, 1440.0]) {
    testWidgets(
      'numeric habits retain units and hydration increments at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final s = HealthState.preview()..enterPreview();
        final distance = Habit(
          'distance',
          'Walk distance',
          numeric: true,
          target: 5,
          unit: 'km',
          total: 2,
        );
        final liters = Habit(
          'liters',
          'Drink water in liters',
          numeric: true,
          target: 2,
          unit: 'L',
          total: 1,
        );
        s.habits
          ..clear()
          ..addAll([distance, liters]);
        await tester.pumpWidget(
          MaterialApp(
            theme: H.theme,
            home: ListenableBuilder(
              listenable: s,
              builder: (_, _) => activityScreen(s)!,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Walk distance'), findsOneWidget);
        expect(
          find.textContaining('2 km'),
          width == 1440 ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(width == 1440 ? 'Logged: 2 km of 5 km' : '2 / 5 km'),
          findsOneWidget,
        );
        final update = find.text('Update total');
        await tester.ensureVisible(update);
        await tester.tap(update);
        await tester.pumpAndSettle();
        expect(find.text('Today’s total (km)'), findsOneWidget);
        await tester.enterText(find.byType(TextFormField), '3');
        await tester.tap(find.text('Save total'));
        await tester.pumpAndSettle();
        expect(distance.total, 3);
        final addWater = find.text(width == 1440 ? '+250 mL' : '+ 250 mL');
        expect(addWater, findsOneWidget);
        await tester.ensureVisible(addWater);
        await tester.tap(addWater);
        await tester.pump();
        expect(liters.total, 1.25);
        expect(
          find.text(width == 1440 ? 'Logged: 1.25 L of 2 L' : '1.25 / 2 L'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('tracked plots and history distinguish reps duration and load', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = HealthState.preview()..enterPreview();
    s.tracked
      ..clear()
      ..addAll(['squat', 'press', 'plank']);
    s.workouts.add(
      Workout('bodyweight', DateTime.utc(2026, 11, 6), 10, [
        WorkoutSet('squat', reps: 15, completed: true),
      ]),
    );
    s.route = 'tracked';
    await tester.pumpWidget(
      MaterialApp(theme: H.theme, home: progressScreen(s)),
    );
    await tester.pump();
    final plots = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((w) => w.properties.label)
        .whereType<String>()
        .toList();
    expect(plots, contains('Total repetitions per workout'));
    expect(plots, contains('Total duration in seconds per workout'));
    expect(plots, contains('Best load in kg with reps by workout'));
    expect(find.text('Repetitions · reps'), findsOneWidget);
    expect(find.text('Duration · seconds'), findsOneWidget);
    expect(find.text('Load · kg'), findsOneWidget);
    expect(find.text('Bodyweight squat: 15 reps'), findsOneWidget);
    expect(find.textContaining('Bodyweight squat: 8 kg'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'habit list and details convert water units and preserve other totals',
    (tester) async {
      final s = HealthState.preview()..enterPreview();
      final distance = Habit(
        'distance',
        'Distance',
        numeric: true,
        target: 5,
        unit: 'km',
        total: 0.0001,
      );
      final liters = Habit(
        'liters',
        'Water in liters',
        numeric: true,
        target: 2,
        unit: 'L',
        total: 1,
      );
      final ml = Habit(
        'ml',
        'Water in milliliters',
        numeric: true,
        target: 2000,
        unit: 'mL',
        total: 1000,
      );
      s.habits
        ..clear()
        ..addAll([distance, liters, ml]);
      s.route = 'habits';
      await tester.pumpWidget(
        MaterialApp(
          theme: H.theme,
          home: ListenableBuilder(
            listenable: s,
            builder: (_, _) => activityScreen(s)!,
          ),
        ),
      );
      expect(find.byTooltip('Log 250 mL'), findsNWidgets(2));
      await tester.ensureVisible(find.byTooltip('Update total'));
      await tester.tap(find.byTooltip('Update total'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '0.0001',
      );
      await tester.tap(find.text('Save total'));
      await tester.pumpAndSettle();
      expect(distance.total, 0.0001);
      await tester.ensureVisible(find.byTooltip('Log 250 mL').first);
      await tester.tap(find.byTooltip('Log 250 mL').first);
      await tester.pump();
      expect(liters.total, 1.25);
      await tester.ensureVisible(find.byTooltip('Log 250 mL').last);
      await tester.tap(find.byTooltip('Log 250 mL').last);
      await tester.pump();
      expect(ml.total, 1250);
      s.selectedHabitId = distance.id;
      s.go('habit-detail');
      await tester.pump();
      expect(find.text('Quick Log Increments'), findsNothing);
      expect(find.text('Update custom total'), findsOneWidget);
      s.selectedHabitId = liters.id;
      s.changed();
      await tester.pump();
      await tester.ensureVisible(find.text('+ 500 mL'));
      await tester.tap(find.text('+ 500 mL'));
      await tester.pump();
      expect(liters.total, 1.75);
      expect(tester.takeException(), isNull);
    },
  );
}
