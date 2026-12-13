import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/app.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  if (Platform.environment['EXPORT_SCREENS'] != '1') return;
  setUpAll(() async {
    for (final entry in {
      'DM Sans': 'dm-sans.ttf',
      'Noto Serif': 'noto-serif.ttf',
    }.entries) {
      final loader = FontLoader(entry.key)
        ..addFont(rootBundle.load('assets/fonts/${entry.value}'));
      await loader.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  final fullPage = Platform.environment['FULL_PAGE'] == '1';
  final mobile = [
    'login',
    'signup',
    'recovery',
    'temporary',
    'today',
    'habits',
    'habit-add',
    'habit-detail',
    'exercises',
    'exercise-detail',
    'workout',
    'workout-saved',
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
  ];
  final desktop = [
    'login',
    'today',
    'exercises',
    'tracked',
    'summary-preview',
    'admin-login',
    'admin-catalog',
    'admin-editor',
    'admin-publish',
    'admin-image',
    'admin-image-review',
    'admin-jobs',
    'admin-users',
    'admin-reports',
  ];
  for (final platform in ['android', 'web']) {
    for (final route in platform == 'android' ? mobile : desktop) {
      testWidgets('render $platform $route', (tester) async {
        tester.view.physicalSize = platform == 'android'
            ? Size(412, fullPage ? 1600 : 892)
            : const Size(1440, 1024);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final state = HealthState.preview()..enterPreview();
        if (route == 'workout' || route == 'workout-saved') {
          state.startWorkout();
        }
        state.generateSummary();
        await tester.pumpWidget(InHealthApp(state: state, initialRoute: route));
        await tester.runAsync(() async {
          final context = tester.element(find.byType(InHealthApp));
          final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
          for (final path in manifest.listAssets().where(
            (p) => p.endsWith('.png'),
          )) {
            if (!context.mounted) break;
            await precacheImage(AssetImage(path), context);
          }
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$platform $route');
        await expectLater(
          find.byType(InHealthApp),
          matchesGoldenFile(
            '../../assets/qa/flutter/$platform-$route${fullPage ? '-full' : ''}.png',
          ),
        );
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      });
    }
  }
}
