import 'package:flutter/material.dart';

import '../core/connected_state.dart';
import '../core/ui.dart';

class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.state});
  final ConnectedState state;
  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final password = TextEditingController(),
      confirmation = TextEditingController();
  bool sending = false;
  String? error;
  @override
  void dispose() {
    password.dispose();
    confirmation.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    setState(() {
      sending = true;
      error = null;
    });
    final deleted = await widget.state.deleteAccount(
      password.text,
      confirmation.text,
    );
    if (!mounted) return;
    if (deleted) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      sending = false;
      error =
          widget.state.error ?? 'Deletion was not confirmed. Please try again.';
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !sending,
    child: AlertDialog(
      title: Text('Permanently delete account?', style: H.serif(24)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This removes your account, habits, workouts, measurements, saved summaries and peer connections. All sessions will stop working. This cannot be undone.',
              ),
              const SizedBox(height: 18),
              TextField(
                controller: password,
                enabled: !sending,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: confirmation,
                enabled: !sending,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Type DELETE to confirm',
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (error != null) ...[
                const SizedBox(height: 14),
                Text(error!, style: const TextStyle(color: Color(0xFF9B3D37))),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: sending ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF9B3D37),
          ),
          onPressed:
              sending || password.text.isEmpty || confirmation.text != 'DELETE'
              ? null
              : submit,
          child: Text(sending ? 'Deleting…' : 'Delete permanently'),
        ),
      ],
    ),
  );
}
