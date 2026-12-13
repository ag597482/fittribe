import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test('Indian phone accepts 10 digits and rejects other formats', () {
    expect(validPhone('9876543210'), isTrue);
    expect(validPhone('1234567890'), isFalse);
    expect(validPhone('+919876543210'), isFalse);
  });
  test('temporary password gates all user routes', () {
    final s = HealthState.preview()..enterPreview();
    s.requirePasswordChange();
    s.go('today');
    expect(s.route, 'temporary');
    s.completePasswordChange();
    expect(s.route, 'today');
  });
  test('only completed workout sets feed selected exercise metrics', () {
    final s = HealthState.preview()..startWorkout();
    s.draftSets[0].completed = true;
    s.draftSets[1].completed = false;
    final before = s.workouts.length;
    s.finishWorkout();
    expect(s.workouts.length, before + 1);
    expect(s.workouts.last.sets.length, 1);
    expect(s.workouts.last.sets.single.load, 8);
    s.setTracked('press', false);
    expect(s.workouts.last.sets.length, 1);
  });
  test('summary save is immutable and explicit', () {
    final s = HealthState.preview();
    final before = s.summaries.length;
    s.generateSummary();
    expect(s.summaries.length, before);
    final saved = s.saveSummary();
    final count = saved.workoutCount;
    s.startWorkout();
    s.draftSets.first.completed = true;
    s.finishWorkout();
    s.generateSummary();
    expect(saved.workoutCount, count);
    expect(s.summaries.length, before + 1);
  });
  test('generated and saved summaries preserve fractional load precision', () {
    final s = HealthState.preview();
    s.workouts.clear();
    s.workouts.add(
      Workout('fractional', DateTime.utc(2026, 10, 28), 20, [
        WorkoutSet('press', load: 7.5, reps: 10, completed: true),
      ]),
    );
    s.generateSummary();
    expect(s.preview!.metrics['Dumbbell shoulder press'], '7.5 kg × 10 reps');
    expect(
      s.saveSummary().metrics['Dumbbell shoulder press'],
      '7.5 kg × 10 reps',
    );
  });
  test('sharing starts private and changes independently', () {
    final s = HealthState.preview();
    final p = s.peers.first;
    expect(p.sharing, [false, false, false]);
    s.updateSharing(p.id, [true, false, false]);
    expect(p.sharing, [true, false, false]);
    expect(s.peers[1].sharing, [false, false, false]);
  });
}
