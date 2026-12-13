import 'package:flutter_test/flutter_test.dart';
import 'package:in_health_frontend/core/state.dart';

void main() {
  test('Back cannot revisit blocked peer or re-enable sharing', () {
    final s = HealthState.preview()..enterPreview();
    s.go('peers');
    s.go('peer-progress');
    s.go('sharing');
    s.selectedPeer.blocked = true;
    s.selectedPeer.accepted = false;
    s.go('peers');
    s.back();
    expect(s.route, 'peers');
    s.go('sharing');
    expect(s.route, 'peers');
  });
  test('Back cannot reopen removed peer', () {
    final s = HealthState.preview()..enterPreview();
    s.go('peers');
    s.go('peer-progress');
    s.peers.remove(s.selectedPeer);
    s.go('peers');
    s.back();
    expect(s.route, 'peers');
  });
  test('completion excludes habits not scheduled for the IST weekday', () {
    final s = HealthState.preview();
    s.habits.first.days = [istNow.weekday % 7];
    expect(s.completedHabits, 1);
  });
  test('a newly connected peer grants no aggregate access by default', () {
    expect(Peer('new', 'New peer').received, [false, false, false]);
  });
}
