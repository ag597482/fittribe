import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/ui.dart';
import 'package:in_health_frontend/features/auth.dart';

import 'connected_state_test.dart' show json;

void main() {
  testWidgets('restricted account can log out without completing reset', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = MemoryStore();
    final state = ConnectedState(
      store: store,
      api: HealthApi(
        DeviceConfig('https://test.example'),
        client: MockClient((r) async {
          if (r.url.path.endsWith('/auth/login')) {
            return json({
              'user': {'id': 'reset-user', 'display_name': 'Reset user'},
              'token': 'restricted-token',
              'must_change_password': true,
            });
          }
          return json({});
        }),
      ),
    )..loading = false;
    addTearDown(state.dispose);
    await state.authenticate(
      login: '9876543210',
      password: 'temporary-password',
    );
    expect(state.requiresPasswordChange, isTrue);
    await tester.pumpWidget(
      MaterialApp(
        theme: H.theme,
        home: ListenableBuilder(
          listenable: state,
          builder: (_, _) =>
              AuthScreen(key: ValueKey(state.route), state: state),
        ),
      ),
    );
    expect(find.text('Skip'), findsNothing);
    final logout = find.text('Log out');
    expect(logout, findsOneWidget);
    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(state.signedIn, isFalse);
    expect(state.route, 'login');
    expect(state.api.token, isNull);
    expect(
      store.values.values.any((v) => v.contains('restricted-token')),
      isFalse,
    );
  });
}
