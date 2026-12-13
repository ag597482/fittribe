import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test('published metadata stays unchanged until explicit publish', () {
    final s = HealthState.preview()..enterPreview(asAdmin: true);
    final oldName = s.adminExercises.first.name;
    s.saveAdminDraft(
      s.selectedAdminExercise.copy()..name = 'Revised shoulder press',
    );
    expect(s.adminExercises.first.name, oldName);
    expect(s.adminExercises.first.status, 'Published');
    expect(s.selectedAdminExercise.name, 'Revised shoulder press');
    s.publishAdminDraft();
    expect(s.adminExercises.first.name, 'Revised shoulder press');
    expect(s.adminDrafts, isEmpty);
  });
  test('image approval attaches to owner even after navigating to another exercise', () {
    final s = HealthState.preview()..enterPreview(asAdmin: true);
    s.jobs.add(
      ImageJob(
        'test',
        'Renamed plank',
        'Ready for review',
        exerciseId: 'a3',
        artworkId: 'plank',
      ),
    );
    s.selectedJobId = 'test';
    s.selectedAdminId = 'a1';
    expect(s.approveImageJob(), isTrue);
    expect(s.adminDrafts['a3']!.artworkId, 'plank');
    expect(s.adminDrafts['a3']!.status, 'Draft');
    expect(s.adminDrafts.containsKey('a1'), isFalse);
    s.publishAdminDraft();
    expect(s.adminExercises.firstWhere((e) => e.id == 'a3').artworkId, 'plank');
  });
  test('discarded and queued image jobs cannot be approved', () {
    final s = HealthState.preview();
    s.selectedJobId = 'j1';
    expect(s.approveImageJob(), isFalse);
    s.selectedJob.status = 'Discarded';
    expect(s.approveImageJob(), isFalse);
    expect(s.adminDrafts, isEmpty);
  });
  test('summary handles an empty active habit list', () {
    final s = HealthState.preview()..enterPreview();
    for (final h in s.habits) {
      h.archived = true;
    }
    s.summaryWeek = '2 Nov – 8 Nov 2026 · IST';
    s.generateSummary();
    expect(s.preview!.habitPercent, 0);
  });
  test('anonymous and ordinary user routes cannot enter admin workspace', () {
    final s = HealthState.preview();
    s.go('today');
    expect(s.route, 'login');
    s.enterPreview();
    s.go('admin-users');
    expect(s.route, 'today');
  });
}
