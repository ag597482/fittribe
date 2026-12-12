import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'core/state.dart';
import 'core/connected_state.dart';
import 'core/reminder_coordinator.dart';
import 'features/connected.dart';
import 'core/ui.dart';
import 'features/auth.dart';
import 'features/activity.dart';
import 'features/progress.dart';
import 'features/community.dart';
import 'features/admin.dart';

class InHealthApp extends StatefulWidget {
  const InHealthApp({super.key, this.state, this.initialRoute});
  final HealthState? state;
  final String? initialRoute;
  @override
  State<InHealthApp> createState() => _InHealthAppState();
}

class _InHealthAppState extends State<InHealthApp> {
  late final HealthState state;
  ReminderCoordinator? reminders;
  @override
  void initState() {
    super.initState();
    state = widget.state ?? ConnectedState();
    if (state is ConnectedState) {
      if (widget.state == null) {
        reminders = ReminderCoordinator(state as ConnectedState);
      }
      const configured = String.fromEnvironment('ADMIN_WEB_URL');
      final adminUri = configured.isNotEmpty
          ? Uri.parse(configured)
          : Uri.base.replace(port: 18083);
      final isAdminOrigin = kIsWeb && Uri.base.origin == adminUri.origin;
      (state as ConnectedState).initialize(adminEntry: isAdminOrigin);
    } else if (widget.initialRoute != null) {
      final initial = widget.initialRoute!;
      if (!HealthState.authRoutes.contains(initial) && state.isPreview) {
        state.enterPreview(asAdmin: initial.startsWith('admin-'));
      }
      state.go(initial);
    }
  }

  @override
  void dispose() {
    reminders?.dispose();
    if (widget.state == null) state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FitTribe',
    debugShowCheckedModeBanner: false,
    theme: H.theme,
    builder: (context, child) {
      const expiry = String.fromEnvironment('DEMO_EXPIRES_AT');
      if (expiry.isEmpty) return child!;
      return Column(
        children: [
          Material(
            color: H.sage,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  'Temporary demo · App and demo records will be deleted at $expiry. Use test data only.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: H.ink),
                ),
              ),
            ),
          ),
          Expanded(child: child!),
        ],
      );
    },
    home: ListenableBuilder(
      listenable: state,
      builder: (context, _) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) state.back();
        },
        child: KeyedSubtree(
          key: ValueKey(state.route),
          child: HealthState.authRoutes.contains(state.route)
              ? AuthScreen(key: ValueKey(state.route), state: state)
              : state is ConnectedState
              ? ConnectedScreen(
                  key: ValueKey(state.route),
                  state: state as ConnectedState,
                  reminders: reminders,
                )
              : adminScreen(state) ??
                    activityScreen(state) ??
                    progressScreen(state) ??
                    communityScreen(state) ??
                    HealthShell(
                      state: state,
                      title: 'Page unavailable',
                      child: Column(
                        children: [
                          const Heading('Let’s get you back'),
                          const SizedBox(height: 20),
                          ActionButton(
                            'Back to Today',
                            onPressed: () => state.go('today'),
                          ),
                        ],
                      ),
                    ),
        ),
      ),
    ),
  );
}
