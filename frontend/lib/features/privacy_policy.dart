import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ui.dart';

class PrivacyPolicyPage extends StatefulWidget {
  const PrivacyPolicyPage({super.key});
  @override
  State<PrivacyPolicyPage> createState() => _PrivacyPolicyPageState();
}

class _PrivacyPolicyPageState extends State<PrivacyPolicyPage> {
  late final Future<Map<String, dynamic>> policy = rootBundle
      .loadString('assets/legal/privacy.json')
      .then((text) => jsonDecode(text) as Map<String, dynamic>);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy policy')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: policy,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: SelectableText(
              'Read the privacy policy at /privacy.html or contact contact.to.indra@gmail.com.',
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snapshot.data!;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(data['title'] as String, style: H.serif(30)),
                const SizedBox(height: 12),
                Text('Updated ${data['updated']} · ${data['operator']}'),
                for (final item in data['sections'] as List) ...[
                  const SizedBox(height: 26),
                  Text(item['title'] as String, style: H.serif(23)),
                  const SizedBox(height: 10),
                  SelectableText(item['body'] as String),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
