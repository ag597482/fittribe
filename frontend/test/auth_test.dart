import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/state.dart';
import 'package:in_health_frontend/core/ui.dart';
import 'package:in_health_frontend/features/auth.dart';

void main() {
  Widget auth(HealthState s) => MaterialApp(
    theme: H.theme,
    home: ListenableBuilder(
      listenable: s,
      builder: (context, _) => AuthScreen(key: ValueKey(s.route), state: s),
    ),
  );
  testWidgets('login validates phone and never offers OTP', (tester) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final s = HealthState.preview();
    await tester.pumpWidget(auth(s));
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a valid 10-digit Indian mobile number'),
      findsOneWidget,
    );
    expect(find.textContaining('OTP'), findsNothing);
    expect(s.signedIn, isFalse);
    await tester.enterText(find.byType(TextFormField).first, '9876543210');
    await tester.enterText(find.byType(TextFormField).last, 'samplepass');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    expect(s.signedIn, isTrue);
  });
  testWidgets(
    'recovery points to an administrator without a verification form',
    (tester) async {
      final s = HealthState.preview()..go('recovery');
      await tester.pumpWidget(auth(s));
      expect(
        find.text('Contact your administrator to reset your password.'),
        findsOneWidget,
      );
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Copy contact details'), findsOneWidget);
    },
  );
  testWidgets(
    'temporary password requires matching new password and has no skip',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = HealthState.preview()..requirePasswordChange();
      await tester.pumpWidget(auth(s));
      expect(find.text('Skip'), findsNothing);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'temporary1');
      await tester.enterText(fields.at(1), 'newpass123');
      await tester.enterText(fields.at(2), 'different');
      await tester.tap(find.text('Update password'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(s.requiresPasswordChange, isTrue);
      await tester.enterText(fields.at(2), 'newpass123');
      await tester.tap(find.text('Update password'));
      await tester.pumpAndSettle();
      expect(s.requiresPasswordChange, isFalse);
    },
  );
}
