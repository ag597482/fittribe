import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

import 'connected_state_test.dart' show defaults, json, stateWith;
import 'connected_ui_test.dart' show app;

Json habit({String kind = 'binary', int version = 1, String name = 'Walk'}) => {
  'id': 'h1',
  'name': name,
  'kind': kind,
  'unit': kind == 'count' ? 'ml' : '',
  'target_value': kind == 'count' ? 2000 : 1,
  'weekdays': [1, 3, 5],
  'start_date': '2026-01-01',
  'streak': 3,
  'version': version,
};
Future<void> mount(
  WidgetTester tester,
  ConnectedState s, {
  String route = 'habit-detail',
  double width = 412,
}) async {
  tester.view.physicalSize = Size(width, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(s.dispose);
  s
    ..signedIn = true
    ..route = route;
  await tester.pumpWidget(app(s));
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 1440.0]) {
    testWidgets('habit list and detail show scheduled-day streak at $width', (
      tester,
    ) async {
      final s = stateWith((r) async => defaults(r))..habitRows = [habit()];
      await mount(tester, s, route: 'habits', width: width);
      expect(find.text('Streak: 3 scheduled days'), findsOneWidget);
      await tap(tester, 'Walk');
      expect(find.text('3 scheduled days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('refreshed detail edits use latest name and version', (
    tester,
  ) async {
    Json? body;
    final fresh = habit(name: 'Updated walk', version: 3);
    final s =
        stateWith((r) async {
            if (r.method == 'PATCH') {
              body = object(jsonDecode(r.body));
              return json({...fresh, 'version': 4});
            }
            return defaults(r);
          })
          ..selectedRow = habit()
          ..habitRows = [fresh];
    await mount(tester, s);
    expect(find.text('Updated walk'), findsOneWidget);
    await tap(tester, 'Edit habit & reminder');
    await tap(tester, 'Save habit');
    expect(body?['expected_version'], 3);
    expect(body?['name'], 'Updated walk');
  });
  testWidgets(
    'newer acknowledged save is retained if refresh has not completed',
    (tester) async {
      final s = stateWith((r) async => defaults(r))
        ..selectedRow = habit(name: 'Acknowledged edit', version: 4)
        ..habitRows = [habit(version: 3)];
      await mount(tester, s);
      expect(find.text('Acknowledged edit'), findsOneWidget);
    },
  );
  for (final stale in [false, true]) {
    testWidgets(
      'detail blocks check-in for ${stale ? 'stale' : 'unscheduled'} day',
      (tester) async {
        final s = stateWith((r) async => defaults(r))..selectedRow = habit();
        s.today = {
          'date': dateKey(istNow.subtract(Duration(days: stale ? 1 : 0))),
          'habits': stale ? [habit()] : [],
        };
        await mount(tester, s);
        expect(find.text('Log today'), findsNothing);
        expect(
          find.text(
            stale ? 'Refresh before logging today.' : 'Not scheduled today.',
          ),
          findsOneWidget,
        );
      },
    );
  }
  testWidgets('pending archive permits final-day undo but prevents editing', (
    tester,
  ) async {
    Json? body;
    final h = {
      ...habit(),
      'archived_from_date': dateKey(istNow.add(const Duration(days: 1))),
    };
    final s = stateWith((r) async {
      if (r.method == 'PUT') body = object(jsonDecode(r.body));
      return defaults(r);
    })..selectedRow = h;
    s.today = {
      'date': dateKey(istNow),
      'habits': [
        {...h, 'completed': true, 'log_version': 2},
      ],
    };
    await mount(tester, s);
    expect(find.text('Edit habit & reminder'), findsNothing);
    expect(find.text('Archive habit'), findsNothing);
    await tap(tester, 'Undo today');
    expect(body?['value'], 0);
    expect(body?['expected_version'], 2);
  });
  for (final value in ['NaN', 'Infinity', '1000000000', '-1']) {
    testWidgets('editor keeps invalid target $value open without a request', (
      tester,
    ) async {
      var writes = 0;
      final s = stateWith((r) async {
        if (r.method == 'POST') writes++;
        return defaults(r);
      });
      await mount(tester, s, route: 'habits');
      await tap(tester, 'Create habit');
      await tester.enterText(
        find.widgetWithText(TextField, 'Habit name'),
        'Water',
      );
      await tester.tap(find.widgetWithText(SwitchListTile, 'Track a number'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Daily target'),
        value,
      );
      await tap(tester, 'Save habit');
      expect(find.text('Save habit'), findsOneWidget);
      expect(writes, 0);
    });
  }
  testWidgets('numeric log rejects nonfinite total before sending', (
    tester,
  ) async {
    var writes = 0;
    final h = habit(kind: 'count');
    final s = stateWith((r) async {
      if (r.method == 'PUT') writes++;
      return defaults(r);
    })..selectedRow = h;
    s.today = {
      'date': dateKey(istNow),
      'habits': [h],
    };
    await mount(tester, s);
    await tap(tester, 'Log today');
    await tester.enterText(find.byType(TextField), 'Infinity');
    await tap(tester, 'Save');
    expect(writes, 0);
    expect(
      find.text('Enter a finite total between 0 and 999999999.'),
      findsOneWidget,
    );
  });
  testWidgets('create numeric habit maps weekday selections and units', (
    tester,
  ) async {
    Json? body;
    final s = stateWith((r) async {
      if (r.method == 'POST' && r.url.path.endsWith('/habits')) {
        body = object(jsonDecode(r.body));
        return json({'id': 'h1', 'version': 1});
      }
      return defaults(r);
    });
    await mount(tester, s, route: 'habits');
    await tap(tester, 'Create habit');
    await tester.enterText(
      find.widgetWithText(TextField, 'Habit name'),
      'Water',
    );
    await tester.tap(find.widgetWithText(SwitchListTile, 'Track a number'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Daily target'),
      '2000',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Unit (mL, steps…)'),
      'ml',
    );
    for (final day in ['Tue', 'Thu', 'Sat', 'Sun']) {
      await tap(tester, day);
    }
    await tap(tester, 'Save habit');
    expect(body?['kind'], 'count');
    expect(body?['target_value'], 2000);
    expect(body?['unit'], 'ml');
    expect(body?['weekdays'], [1, 3, 5]);
  });
  testWidgets('archive requires confirmation and sends current version', (
    tester,
  ) async {
    Json? body;
    final s = stateWith((r) async {
      if (r.url.path.endsWith('/archive')) body = object(jsonDecode(r.body));
      return defaults(r);
    })..selectedRow = habit(version: 4);
    await mount(tester, s);
    await tap(tester, 'Archive habit');
    expect(body, isNull);
    await tap(tester, 'Cancel');
    expect(body, isNull);
    await tap(tester, 'Archive habit');
    await tap(tester, 'Archive');
    expect(body?['expected_version'], 4);
    expect(s.route, 'habits');
  });
  testWidgets('logged totals are shown newest first with a clear range', (
    tester,
  ) async {
    final s = stateWith((r) async {
      if (r.url.path.endsWith('/logs')) {
        return json({
          'items': [
            {'local_date': '2026-12-10', 'value': 1},
            {'local_date': '2026-12-12', 'value': 0},
          ],
          'next_cursor': '',
        });
      }
      return defaults(r);
    })..selectedRow = habit();
    await mount(tester, s);
    await tester.ensureVisible(find.text('View logged totals'));
    await tester.tap(find.text('View logged totals'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Logged totals · last 30 days'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('2026-12-12')).dy,
      lessThan(tester.getTopLeft(find.text('2026-12-10')).dy),
    );
    await tap(tester, 'Close');
  });
}
