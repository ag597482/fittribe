import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/connected_state.dart';
import '../core/ui.dart';

void openDeviceSettings(BuildContext context, ConnectedState state) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => DeviceSettings(state: state)));
}

class DeviceSettings extends StatefulWidget {
  const DeviceSettings({super.key, required this.state});
  final ConnectedState state;
  @override
  State<DeviceSettings> createState() => _DeviceSettingsState();
}

class _DeviceSettingsState extends State<DeviceSettings> {
  late final url = TextEditingController(text: widget.state.config.baseUrl);
  late final timeout = TextEditingController(
    text: '${widget.state.config.timeoutSeconds}',
  );
  String? status;
  bool checking = false;
  @override
  void dispose() {
    url.dispose();
    timeout.dispose();
    super.dispose();
  }

  DeviceConfig read() =>
      DeviceConfig(url.text, timeoutSeconds: int.tryParse(timeout.text) ?? 0);
  Future<void> test() async {
    setState(() {
      checking = true;
      status = null;
    });
    HealthApi? probe;
    try {
      probe = HealthApi(read());
      await probe.readiness();
      if (mounted) setState(() => status = 'Server is ready.');
    } catch (e) {
      if (mounted) setState(() => status = widget.state.message(e));
    } finally {
      probe?.client.close();
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> save() async {
    try {
      final ok = await widget.state.applyConfig(read());
      if (!mounted) return;
      if (ok) {
        Navigator.pop(context);
      } else {
        setState(() => status = widget.state.error);
      }
    } catch (e) {
      setState(() => status = widget.state.message(e));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Connection settings')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: gap([
            const Heading(
              'Choose your server',
              subtitle: 'Settings are saved on this device.',
            ),
            TextField(
              controller: url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'API base URL',
                helperText: '/api/v1 is appended when needed',
              ),
            ),
            TextField(
              controller: timeout,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Request timeout (5–60 seconds)',
              ),
            ),
            const Note(
              'Changing servers signs you out and clears cached personal data. Finish or discard an active workout first.',
            ),
            const Note(
              'Web sign-in uses secure cookies. Remote servers must use a compatible same-site origin or proxy.',
            ),
            if (status != null) Note(status!),
            ActionButton(
              checking ? 'Testing…' : 'Test connection',
              onPressed: checking ? null : test,
            ),
            ActionButton('Save settings', onPressed: checking ? null : save),
            TextButton(
              onPressed: () {
                final d = DeviceConfig.defaults();
                setState(() {
                  url.text = d.baseUrl;
                  timeout.text = '${d.timeoutSeconds}';
                  status = 'Defaults loaded. Save to apply.';
                });
              },
              child: const Text('Reset to defaults'),
            ),
          ]),
        ),
      ),
    ),
  );
}
