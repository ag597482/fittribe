import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/app.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  setUpAll(() async {
    for (final e in {
      'DM Sans': 'dm-sans.ttf',
      'Noto Serif': 'noto-serif.ttf',
    }.entries) {
      await (FontLoader(
        e.key,
      )..addFont(rootBundle.load('assets/fonts/${e.value}'))).load();
    }
  });
  void desktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1440, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('Pending filter includes the unresolved report', (tester) async {
    desktop(tester);
    await tester.pumpWidget(
      InHealthApp(state: HealthState.preview(), initialRoute: 'admin-reports'),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Pending'));
    await tester.pumpAndSettle();
    expect(find.text('Arjun Sharma\n→ Kabir'), findsOneWidget);
  });
  testWidgets(
    'image review preserves submitted prompt style and aspect ratio',
    (tester) async {
      desktop(tester);
      final s = HealthState.preview();
      await tester.pumpWidget(
        InHealthApp(state: s, initialRoute: 'admin-image'),
      );
      await tester.enterText(
        find.byType(TextField),
        'Show a seated shoulder press with clear hand positions.',
      );
      for (final text in ['Movement diagram', '1:1 Square', 'Generate image']) {
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }
      expect(s.route, 'admin-image-review');
      expect(
        find.text('Show a seated shoulder press with clear hand positions.'),
        findsOneWidget,
      );
      expect(find.text('Movement diagram'), findsOneWidget);
      expect(find.text('1:1 Square'), findsOneWidget);
    },
  );
}
