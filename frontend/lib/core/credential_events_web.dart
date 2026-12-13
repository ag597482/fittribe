import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Stream<String> credentialChanges() {
  late final StreamController<String> changes;
  final listener = ((web.StorageEvent event) {
    if (event.storageArea != web.window.localStorage) return;
    final key = event.key;
    if (key == null) {
      changes.add('*');
    } else if (key.startsWith('flutter.fittribe.auth.')) {
      // SharedPreferences' web implementation uses the flutter. prefix.
      changes.add(key.substring('flutter.'.length));
    }
  }).toJS;
  changes = StreamController<String>.broadcast(
    onListen: () => web.window.addEventListener('storage', listener),
    onCancel: () => web.window.removeEventListener('storage', listener),
  );
  return changes.stream;
}
