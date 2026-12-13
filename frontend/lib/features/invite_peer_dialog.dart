import 'package:flutter/material.dart';

import '../core/connected_state.dart';
import '../core/peer_phone.dart';

class InvitePeerDialog extends StatefulWidget {
  const InvitePeerDialog({super.key, required this.state});
  final ConnectedState state;

  @override
  State<InvitePeerDialog> createState() => _InvitePeerDialogState();
}

class _InvitePeerDialogState extends State<InvitePeerDialog> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !_form.currentState!.validate()) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final sent = await widget.state.sendPhoneInvitation(_phone.text.trim());
    if (!mounted) return;
    if (sent) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _sending = false;
        _error =
            widget.state.error ??
            'Invitation could not be sent. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: AlertDialog(
      title: const Text('Invite by phone'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter the mobile number your peer uses for FitTribe. They can accept or decline in Peers.',
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _phone,
                  enabled: !_sending,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.send,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixText: '+91 ',
                    hintText: '10-digit Indian mobile number',
                  ),
                  validator: (value) => peerMobileNumber(value ?? '') != null
                      ? null
                      : 'Enter a valid 10-digit Indian mobile number.',
                  onFieldSubmitted: (_) => _send(),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Progress stays private until you connect and choose what to share.',
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _sending ? null : _send,
          child: Text(_sending ? 'Sending…' : 'Send invitation'),
        ),
      ],
    ),
  );
}
