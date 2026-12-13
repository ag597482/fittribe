import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_health_frontend/core/api.dart';
import 'package:in_health_frontend/core/connected_state.dart';

void main() {
  test('endpoint validates and appends API path', () {
    expect(
      DeviceConfig(' http://127.0.0.1:18081/ ').baseUrl,
      'http://127.0.0.1:18081/api/v1',
    );
    expect(
      DeviceConfig('https://example.test/api/v1/').baseUrl,
      'https://example.test/api/v1',
    );
    for (final bad in [
      'ftp://host',
      'https://u:p@host',
      'https://host?q=a',
      'https://host/../api/v1',
    ]) {
      expect(() => DeviceConfig(bad), throwsFormatException);
    }
    expect(
      () => DeviceConfig('https://host', timeoutSeconds: 4),
      throwsFormatException,
    );
  });
  test('API preserves typed mutation and surfaces server rejection', () async {
    final requests = <http.Request>[];
    final api = HealthApi(
      DeviceConfig('https://host'),
      client: MockClient((r) async {
        requests.add(r);
        return http.Response(
          jsonEncode({
            'error': {'code': 'CONFLICT', 'message': 'Changed elsewhere'},
          }),
          409,
        );
      }),
    );
    await expectLater(
      api.send(
        'PUT',
        '/habits/a/logs/2026-11-06',
        body: {'expected_version': 0, 'value': 500},
      ),
      throwsA(isA<ApiException>()),
    );
    expect(jsonDecode(requests.single.body), {
      'expected_version': 0,
      'value': 500,
    });
    expect(requests.single.url.path, '/api/v1/habits/a/logs/2026-11-06');
  });
  test('production state starts empty and cannot enter preview', () {
    final state = ConnectedState(store: MemoryStore());
    expect(state.habits, isEmpty);
    expect(state.workouts, isEmpty);
    expect(state.signedIn, isFalse);
    state.enterPreview();
    expect(state.signedIn, isFalse);
  });
}
