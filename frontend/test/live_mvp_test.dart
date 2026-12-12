import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test(
    'illustrated catalog, typed workouts, progress, summaries and account isolation',
    () async {
      final random = Random.secure();
      final password = List.generate(
        32,
        (_) => random.nextInt(36).toRadixString(36),
      ).join();
      final clients = <ConnectedState>[], accounts = <ConnectedState>[];
      ConnectedState client() {
        final s = ConnectedState(
          store: MemoryStore(),
          api: HealthApi(DeviceConfig('http://127.0.0.1:18081')),
        )..loading = false;
        clients.add(s);
        return s;
      }

      addTearDown(() async {
        try {
          for (final s in accounts) {
            await s.api.send(
              'DELETE',
              '/auth/account',
              body: {'current_password': password, 'confirmation': 'DELETE'},
            );
          }
        } finally {
          for (final s in clients) {
            s.dispose();
          }
        }
      });
      Future<(ConnectedState, String)> signup() async {
        final phone =
            '9876${random.nextInt(1000000).toString().padLeft(6, '0')}';
        final s = client();
        expect(
          await s.authenticate(
            login: phone,
            password: password,
            name: 'MVP acceptance',
          ),
          isTrue,
          reason: s.error,
        );
        accounts.add(s);
        return (s, phone);
      }

      final (user, phone) = await signup();
      expect(user.catalog.length, greaterThanOrEqualTo(9));
      final seeded = user.catalog
          .where((e) => e['illustration_key'] != null)
          .toList();
      expect(seeded.length, greaterThanOrEqualTo(9));
      for (final e in seeded) {
        expect(e['instructions'], isNotEmpty);
        expect(e['status'], 'published');
      }
      final chosen = [
        for (final type in ['reps_load', 'reps_only', 'duration'])
          seeded.firstWhere((e) => e['tracking_type'] == type),
      ];
      for (final e in chosen) {
        expect(await user.track(e, true), isTrue);
      }
      final filtered = await user.api.all(
        '/exercises',
        query: {'muscle': 'chest'},
      );
      expect(filtered, isNotEmpty);
      expect(
        filtered.every((e) => (e['muscle_codes'] as List).contains('chest')),
        isTrue,
      );
      user.beginWorkout(chosen[0]['id'] as String);
      user.workoutStarted = DateTime.now().toUtc().subtract(
        const Duration(minutes: 5),
      );
      user.draftSets.clear();
      user.draftSets.addAll([
        WorkoutSet(
          chosen[0]['id'] as String,
          load: 5,
          reps: 10,
          completed: true,
        ),
        WorkoutSet(chosen[1]['id'] as String, reps: 12, completed: true),
        WorkoutSet(chosen[2]['id'] as String, seconds: 30, completed: true),
      ]);
      user.changed();
      expect(await user.completeWorkout(), isTrue, reason: user.error);
      final workoutId = user.selectedRow!['id'];
      expect(user.draftSets, isEmpty);
      expect(user.completedWorkouts, hasLength(1));
      expect(object(user.aggregate['workouts'])['completed'], 1);
      for (final e in chosen) {
        final progress = await user.api.send(
          'GET',
          '/progress/exercises/${e['id']}',
          query: {
            'from': dateKey(istNow.subtract(const Duration(days: 1))),
            'to': dateKey(istNow.add(const Duration(days: 1))),
          },
        );
        final point = objects(progress['series']).single;
        switch (e['tracking_type']) {
          case 'reps_load':
            expect(point['best_set_load_kg'], 5);
            expect(point['reps_at_best_load'], 10);
          case 'reps_only':
            expect(point['total_reps'], 12);
          case 'duration':
            expect(point['duration_seconds'], 30);
        }
      }
      expect(await user.previewSummary(), isTrue, reason: user.error);
      expect(await user.saveSnapshot(), isTrue, reason: user.error);
      final summaryId = user.selectedSnapshot['id'];
      final savedPayload = user.selectedSnapshot['payload'];
      expect(user.summaryRows, hasLength(1));
      final restored = client();
      expect(
        await restored.authenticate(login: phone, password: password),
        isTrue,
      );
      expect(restored.completedWorkouts.single['id'], workoutId);
      expect(restored.summaryRows.single['id'], summaryId);
      final (other, _) = await signup();
      for (final path in ['/workouts/$workoutId', '/summaries/$summaryId']) {
        await expectLater(
          other.api.send('GET', path),
          throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
        );
      }
      await expectLater(
        user.api.send('GET', '/admin/exercises'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 403)),
      );
      await expectLater(
        user.api.send('GET', '/peer-connections'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 404)),
      );
      // Live aggregates change after deleting a workout; the saved snapshot remains frozen.
      await user.api.send(
        'DELETE',
        '/workouts/$workoutId',
        body: {'expected_version': user.selectedRow!['version']},
      );
      await user.refresh();
      expect(user.completedWorkouts, isEmpty);
      final saved = await user.api.send('GET', '/summaries/$summaryId');
      expect(saved['payload'], savedPayload);
    },
    skip: Platform.environment['FITTRIBE_LIVE_MVP'] != '1',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
