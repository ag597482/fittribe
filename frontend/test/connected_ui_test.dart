import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/ui.dart';
import 'package:in_health_frontend/features/auth.dart';
import 'package:in_health_frontend/features/connected.dart';
import 'package:in_health_frontend/features/device_settings.dart';

Widget app(ConnectedState s, {bool auth = false}) => MaterialApp(
  theme: H.theme,
  home: ListenableBuilder(
    listenable: s,
    builder: (c, _) => auth ? AuthScreen(state: s) : ConnectedScreen(state: s),
  ),
);
void main() {
  testWidgets('production login has hidden settings and no preview bypass', (
    tester,
  ) async {
    final s = ConnectedState(store: MemoryStore())..loading = false;
    await tester.pumpWidget(app(s, auth: true));
    expect(find.text('Explore sample app'), findsNothing);
    expect(find.text('Connection settings'), findsNothing);
    await tester.longPress(find.text('FitTribe').first);
    await tester.pumpAndSettle();
    expect(find.byType(DeviceSettings), findsOneWidget);
    expect(find.text('API base URL'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'not-a-url');
    tester.testTextInput.hide();
    await tester.scrollUntilVisible(
      find.text('Save settings'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter an HTTP'), findsOneWidget);
    expect(s.config.baseUrl, DeviceConfig.defaults().baseUrl);
  });
  testWidgets(
    'rejected login remains logged out and displays the actual request error',
    (tester) async {
      final s = ConnectedState(
        store: MemoryStore(),
        api: HealthApi(
          DeviceConfig('https://test.example'),
          client: MockClient(
            (r) async => http.Response(
              jsonEncode({
                'error': {
                  'code': 'UNAUTHORIZED',
                  'message': 'Invalid credentials',
                },
              }),
              401,
            ),
          ),
        ),
      )..loading = false;
      await tester.pumpWidget(app(s, auth: true));
      await tester.enterText(find.byType(TextFormField).first, '9876543210');
      await tester.enterText(find.byType(TextFormField).last, 'longpassword');
      await tester.ensureVisible(find.text('Log in'));
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(s.signedIn, isFalse);
      expect(find.text('Invalid credentials'), findsWidgets);
    },
  );
  testWidgets(
    'administrator login sends Admin ID rather than phone controller',
    (tester) async {
      Map<String, dynamic>? body;
      final s =
          ConnectedState(
              store: MemoryStore(),
              api: HealthApi(
                DeviceConfig('https://test.example'),
                client: MockClient((r) async {
                  body = jsonDecode(r.body) as Map<String, dynamic>;
                  return http.Response(
                    jsonEncode({
                      'error': {'message': 'Invalid credentials'},
                    }),
                    401,
                  );
                }),
              ),
            )
            ..loading = false
            ..route = 'admin-login';
      await tester.pumpWidget(app(s, auth: true));
      await tester.enterText(find.byType(TextFormField).first, 'admin');
      await tester.enterText(find.byType(TextFormField).last, 'adminpassword');
      await tester.ensureVisible(find.text('Log in'));
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(body, {'admin_id': 'admin', 'password': 'adminpassword'});
    },
  );
  for (final width in [320.0, 1440.0]) {
    testWidgets('connected empty routes render safely at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = ConnectedState(store: MemoryStore())
        ..loading = false
        ..signedIn = true;
      for (final route in [
        'today',
        'habits',
        'exercises',
        'progress',
        'saved-summaries',
        'peers',
        'settings',
        'admin-catalog',
        'admin-jobs',
        'admin-users',
        'admin-reports',
      ]) {
        s.route = route;
        s.admin = route.startsWith('admin-');
        await tester.pumpWidget(app(s));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: route);
      }
    });
  }
}
