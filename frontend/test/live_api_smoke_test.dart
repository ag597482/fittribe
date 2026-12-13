import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

// Opt-in integration test against the local disposable development database.
// Credentials are held in memory and never printed by this test.
void main() {
  test(
    'connected frontend state completes real user and administrator flows',
    () async {
      ConnectedState client() => ConnectedState(
        store: MemoryStore(),
        api: HealthApi(DeviceConfig('http://127.0.0.1:18081')),
      )..loading = false;
      final user = client(), peer = client(), admin = client();
      addTearDown(() {
        user.dispose();
        peer.dispose();
        admin.dispose();
      });
      final suffix = DateTime.now().microsecondsSinceEpoch.toString();
      final phone = '9876${suffix.substring(suffix.length - 6)}';
      final peerPhone = '9875${suffix.substring(suffix.length - 6)}';
      final password = 'HealthIntegration!$suffix';
      expect(
        await user.authenticate(
          login: phone,
          password: password,
          name: 'Integration user',
        ),
        isTrue,
        reason: user.error,
      );
      expect(
        await peer.authenticate(
          login: peerPhone,
          password: password,
          name: 'Integration peer',
        ),
        isTrue,
        reason: peer.error,
      );
      expect(
        await user.saveHabitRow(
          null,
          name: 'Integration walk',
          numeric: true,
          unit: 'steps',
          target: 5000,
          weekdays: [0, 1, 2, 3, 4, 5, 6],
          reminder: true,
          time: '08:30:00',
        ),
        isTrue,
        reason: user.error,
      );
      final habit = user.habitRows.single;
      expect(await user.logHabit(habit, 5000), isTrue, reason: user.error);
      expect(object(user.today['habit_totals'])['completed'], 1);
      expect(user.reminderRows, hasLength(1));
      expect(user.catalog, isNotEmpty);
      final exercise = user.catalog.first;
      expect(await user.track(exercise, true), isTrue, reason: user.error);
      user.beginWorkout('${exercise['id']}');
      user.draftSets.single.completed = true;
      expect(await user.completeWorkout(), isTrue, reason: user.error);
      expect(user.workoutRows, hasLength(1));
      expect(await user.previewSummary(), isTrue, reason: user.error);
      expect(
        object(
          object(user.selectedSnapshot['payload'])['workouts'],
        )['completed'],
        1,
      );
      expect(await user.saveSnapshot(), isTrue, reason: user.error);
      expect(user.summaryRows, hasLength(1));
      expect(await user.createInvite(), isTrue, reason: user.error);
      expect(
        await peer.redeem('${user.invite!['token']}'),
        isTrue,
        reason: peer.error,
      );
      await user.refresh();
      expect(
        await user.peerAction(user.connectionRows.single, 'accept'),
        isTrue,
        reason: user.error,
      );
      expect(
        await user.sharing(user.connectionRows.single, {
          'share_habit_rate': true,
          'share_workout_count': false,
          'share_active_days': false,
        }),
        isTrue,
        reason: user.error,
      );
      await peer.refresh();
      expect(
        await peer.peerProgress(peer.connectionRows.single),
        isTrue,
        reason: peer.error,
      );
      expect(object(peer.peerStats['metrics']).keys, ['habit_completion_rate']);
      expect(
        await peer.reportPeer(
          peer.connectionRows.single,
          'other',
          'Integration test report',
        ),
        isTrue,
        reason: peer.error,
      );
      expect(
        await user.archiveHabit(user.habitRows.single),
        isTrue,
        reason: user.error,
      );
      final adminPassword = (await File(
        '../backend/data/admin-initial-password',
      ).readAsString()).trim();
      expect(
        await admin.authenticate(
          login: 'admin',
          password: adminPassword,
          asAdmin: true,
        ),
        isTrue,
        reason: admin.error,
      );
      expect(await admin.lookupUser(phone), isTrue, reason: admin.error);
      expect(admin.foundUser!['id'], user.principalId);
      expect(
        await admin.saveExercise(null, {
          'name': 'Integration draft $suffix',
          'instructions': 'Stand tall. Move slowly.',
          'difficulty': 'beginner',
          'tracking_type': 'reps_only',
          'muscle_codes': ['legs'],
          'equipment_codes': [],
        }),
        isTrue,
        reason: admin.error,
      );
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAD0lEQVR4nGNg6HABIQgFABVOAzHuboEDAAAAAElFTkSuQmCC',
      );
      expect(
        await admin.uploadImage(admin.selectedRow!, png, 'image/png'),
        isTrue,
        reason: admin.error,
      );
      expect(
        await admin.exerciseAction(admin.selectedRow!, 'publish'),
        isTrue,
        reason: admin.error,
      );
      expect(
        await admin.generateImage(
          admin.selectedRow!,
          'A neutral fitness illustration.',
          'line art',
        ),
        isFalse,
      );
      expect(admin.error, contains('unavailable'));
      final report = admin.reportRows.firstWhere(
        (r) => r['reported_user_id'] == user.principalId,
      );
      expect(
        await admin.run(() async {
          await admin.api.send(
            'PATCH',
            '/admin/reports/${report['id']}',
            body: {'status': 'resolved'},
          );
        }),
        isTrue,
        reason: admin.error,
      );

      expect(
        await admin.exerciseAction(admin.selectedRow!, 'archive'),
        isTrue,
        reason: admin.error,
      );
      expect(await user.signOut(), isTrue, reason: user.error);
      expect(await peer.signOut(), isTrue, reason: peer.error);
      expect(await admin.lookupUser(peerPhone), isTrue, reason: admin.error);
      final temporary = 'Temporary!$suffix';
      expect(
        await admin.userAction('password-reset', {
          'admin_password': adminPassword,
          'temporary_password': temporary,
          'expected_credential_version': admin.foundUser!['credential_version'],
          'reason': 'Integration validation',
        }),
        isTrue,
        reason: admin.error,
      );
      expect(
        await peer.authenticate(login: peerPhone, password: temporary),
        isTrue,
        reason: peer.error,
      );
      expect(peer.requiresPasswordChange, isTrue);
      expect(peer.route, 'temporary');
      expect(
        await peer.changePassword(temporary, 'Changed!$suffix'),
        isTrue,
        reason: peer.error,
      );
      expect(peer.requiresPasswordChange, isFalse);
      expect(await peer.signOut(), isTrue, reason: peer.error);
      expect(await admin.lookupUser(peerPhone), isTrue, reason: admin.error);
      expect(
        await admin.userAction('revoke-access', {
          'expected_credential_version': admin.foundUser!['credential_version'],
          'reason': 'Integration validation',
        }),
        isTrue,
        reason: admin.error,
      );
      expect(await admin.lookupUser(peerPhone), isTrue, reason: admin.error);
      expect(
        await admin.userAction('suspend', {'reason': 'Integration validation'}),
        isTrue,
        reason: admin.error,
      );
      expect(await admin.signOut(), isTrue, reason: admin.error);
    },
    skip: Platform.environment['IN_HEALTH_LIVE'] != '1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
