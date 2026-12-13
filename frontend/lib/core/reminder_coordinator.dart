import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'connected_state.dart';
import 'reminder_delivery.dart';
import 'reminders.dart';
import 'state.dart';

/// Reconciles Android schedules after account/server/schedule changes and
/// refreshes open-app due cards across IST midnight and app resume.
class ReminderCoordinator with WidgetsBindingObserver {
  ReminderCoordinator(this.state) {
    state.addListener(sync);
    WidgetsBinding.instance.addObserver(this);
    timer = Timer.periodic(const Duration(seconds: 30), (_) => tick());
    sync();
  }
  final ConnectedState state;
  final delivery = ReminderDelivery();
  Timer? timer;
  bool disposed = false;
  String signature = '', today = dateKey(istNow);

  void sync({bool force = false}) {
    if (disposed || state.loading) return;
    final enabled =
        state.signedIn &&
        !state.admin &&
        !state.requiresPasswordChange &&
        state.profile['notification_enabled'] == true;
    final next = jsonEncode([
      state.serverKey,
      state.principalId,
      enabled,
      if (enabled) state.habitRows,
      if (enabled) state.reminderRows,
    ]);
    if (!force && next == signature) return;
    signature = next;
    final expected = next;
    final plans = enabled
        ? reminderPlans(state.habitRows, state.reminderRows, DateTime.now())
        : <ReminderPlan>[];
    delivery.replace(plans).then((_) {
      if (!disposed && signature == expected) state.notifyListeners();
    });
  }

  Future<void> enable() async {
    await delivery.requestPermission();
    sync(force: true);
  }

  void tick() {
    if (disposed || !state.signedIn || state.loading) return;
    final next = dateKey(istNow);
    if (today != next && !state.busy) {
      today = next;
      unawaited(
        state.run(state.refresh, reload: false).then((_) => sync(force: true)),
      );
    } else {
      state.notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        this.state.signedIn &&
        !this.state.busy &&
        !this.state.loading) {
      unawaited(
        this.state
            .run(this.state.refresh, reload: false)
            .then((_) => sync(force: true)),
      );
    }
  }

  void dispose() {
    disposed = true;
    timer?.cancel();
    state.removeListener(sync);
    WidgetsBinding.instance.removeObserver(this);
  }
}
