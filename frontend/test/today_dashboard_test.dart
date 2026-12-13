import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

import 'connected_state_test.dart' show defaults, json, stateWith;
import 'connected_ui_test.dart' show app;

Json snapshot({int completed = 0, double total = 0}) => {
  'date': dateKey(istNow),
  'habits': [
    {
      'id': 'walk',
      'name': 'Walk',
      'kind': 'binary',
      'completed': completed > 0,
      'log_version': completed > 0 ? 1 : null,
    },
    {
      'id': 'water',
      'name': 'Water',
      'kind': 'count',
      'unit': 'ml',
      'target_value': 2000,
      'logged_value': total,
      'completed': total >= 2000,
    },
  ],
  'habit_totals': {'scheduled': 2, 'completed': completed},
  'workouts': {'completed': 1},
  'recent_progress': {
    'from': dateKey(istNow.subtract(const Duration(days: 6))),
    'to': dateKey(istNow.add(const Duration(days: 1))),
    'habits': {'scheduled': 14, 'completed': 8, 'completion_rate': 8 / 14},
    'workouts': {'completed': 3, 'duration_seconds': 5400},
    'active_days': 4,
  },
};

Future<void> mount(
  WidgetTester tester,
  ConnectedState s, {
  double width = 412,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(s.dispose);
  s
    ..signedIn = true
    ..route = 'today';
  await tester.pumpWidget(app(s));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1440.0]) {
    testWidgets('Today shows seven-day server progress at $width', (
      tester,
    ) async {
      final s = stateWith((r) async => defaults(r))..today = snapshot();
      // A historical selection on Progress must not replace recent Today data.
      s.aggregate = {
        'habits': {'completed': 999},
      };
      await mount(tester, s, width: width);
      expect(find.text('0 / 2'), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('8 / 14'), findsOneWidget);
      expect(find.text('90'), findsOneWidget);
      expect(find.textContaining('999'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('missing snapshot offers retry rather than fabricated zeros', (
    tester,
  ) async {
    final s = stateWith((r) async => defaults(r));
    await mount(tester, s);
    expect(
      find.text('Today is unavailable. Refresh to try again.'),
      findsOneWidget,
    );
    expect(find.text('0 / 0'), findsNothing);
    expect(find.text('Start workout'), findsNothing);
  });
  testWidgets('old snapshot is clearly dated and does not expose check-ins', (
    tester,
  ) async {
    final s = stateWith((r) async => defaults(r))..today = snapshot();
    s.today['date'] = dateKey(istNow.subtract(const Duration(days: 1)));
    s.offline = true;
    await mount(tester, s);
    expect(
      find.textContaining('Refresh to load today’s habits and progress.'),
      findsOneWidget,
    );
    expect(find.text('Walk'), findsNothing);
    expect(find.text('0 / 2'), findsNothing);
  });
  testWidgets('empty dashboard explains habit and exercise setup', (
    tester,
  ) async {
    final s = stateWith((r) async => defaults(r))
      ..today = {
        'date': dateKey(istNow),
        'habits': [],
        'habit_totals': {'scheduled': 0, 'completed': 0},
        'recent_progress': {
          'habits': {'scheduled': 0, 'completed': 0},
          'workouts': {},
          'active_days': 0,
        },
      };
    await mount(tester, s);
    expect(
      find.text('No habits scheduled today. Add a habit to start your rhythm.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'No exercises are available yet. Your administrator can publish the exercise library.',
      ),
      findsOneWidget,
    );
    expect(find.text('Start workout'), findsNothing);
    expect(find.text('No scheduled habits'), findsOneWidget);
    await tester.ensureVisible(find.text('Create a habit'));
    await tester.tap(find.text('Create a habit'));
    await tester.pumpAndSettle();
    expect(find.text('Save habit'), findsOneWidget);
  });
  testWidgets('workout shortcut starts and continues the same local draft', (
    tester,
  ) async {
    final s = stateWith((r) async => defaults(r))..today = snapshot();
    s.catalog = [
      {'id': 'squat', 'name': 'Squat', 'tracking_type': 'reps_only'},
    ];
    await mount(tester, s);
    await tester.ensureVisible(find.text('Start workout'));
    await tester.tap(find.text('Start workout'));
    await tester.pumpAndSettle();
    expect(s.route, 'workout');
    final draft = s.draftId;
    s.catalog = [];
    s.go('today');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue workout'));
    await tester.tap(find.text('Continue workout'));
    await tester.pumpAndSettle();
    expect(s.route, 'workout');
    expect(s.draftId, draft);
    expect(s.draftSets, hasLength(1));
  });
  testWidgets(
    'Today binary check-in updates the authoritative completion count',
    (tester) async {
      var done = false;
      final s = stateWith((r) async {
        if (r.method == 'PUT' && r.url.path.contains('/habits/walk/logs/')) {
          done = jsonDecode(r.body)['value'] == 1;
          return json({});
        }
        if (r.url.path.endsWith('/today')) {
          return json(snapshot(completed: done ? 1 : 0));
        }
        return defaults(r);
      })..today = snapshot();
      await mount(tester, s);
      await tester.tap(find.byTooltip('Complete Walk'));
      await tester.pumpAndSettle();
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Undo Walk'));
      await tester.pumpAndSettle();
      expect(find.text('0 / 2'), findsOneWidget);
    },
  );
  testWidgets('numeric check-in sends a daily total and refreshes completion', (
    tester,
  ) async {
    double total = 0;
    final s = stateWith((r) async {
      if (r.method == 'PUT' && r.url.path.contains('/habits/water/logs/')) {
        total = (jsonDecode(r.body)['value'] as num).toDouble();
        return json({});
      }
      if (r.url.path.endsWith('/today')) {
        return json(snapshot(completed: total >= 2000 ? 1 : 0, total: total));
      }
      return defaults(r);
    })..today = snapshot();
    await mount(tester, s);
    await tester.tap(find.byTooltip('Log Water'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '2000');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(total, 2000);
    expect(find.text('1 / 2'), findsOneWidget);
  });
  testWidgets('failed check-in preserves counts and shows the server error', (
    tester,
  ) async {
    final s = stateWith((r) async {
      if (r.method == 'PUT') {
        return json({
          'error': {
            'code': 'CONFLICT',
            'message': 'Refresh before editing this check-in.',
          },
        }, 409);
      }
      return defaults(r);
    })..today = snapshot();
    await mount(tester, s);
    await tester.tap(find.byTooltip('Complete Walk'));
    await tester.pumpAndSettle();
    expect(find.text('0 / 2'), findsOneWidget);
    expect(find.text('Refresh before editing this check-in.'), findsOneWidget);
  });
  testWidgets('retry replaces a missing snapshot with server data', (
    tester,
  ) async {
    final s = stateWith(
      (r) async =>
          r.url.path.endsWith('/today') ? json(snapshot()) : defaults(r),
    );
    await mount(tester, s);
    await tester.tap(find.text('Refresh Today'));
    await tester.pumpAndSettle();
    expect(find.text('Walk'), findsOneWidget);
    expect(
      find.text('Today is unavailable. Refresh to try again.'),
      findsNothing,
    );
  });
  test('logging a new IST date never reuses yesterday’s version', () async {
    Json? body;
    final s = stateWith((r) async {
      if (r.method == 'GET' && r.url.path.endsWith('/habits/walk/logs')) {
        return json({
          'items': [
            {'version': 2},
          ],
          'next_cursor': '',
        });
      }
      if (r.method == 'PUT') body = object(jsonDecode(r.body));
      return defaults(r);
    });
    addTearDown(s.dispose);
    s.today = {
      'date': dateKey(istNow.subtract(const Duration(days: 1))),
      'habits': [
        {'id': 'walk', 'log_version': 6},
      ],
    };
    expect(await s.logHabit({'id': 'walk'}, 1), isTrue);
    expect(body?['expected_version'], 2);
  });
}
