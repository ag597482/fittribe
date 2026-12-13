import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;

import 'credential_events.dart'
    if (dart.library.js_interop) 'credential_events_web.dart'
    as session_events;

import 'http_platform.dart' if (dart.library.js_interop) 'http_browser.dart';

class DeviceConfig {
  factory DeviceConfig(String raw, {int timeoutSeconds = 15}) {
    final value = raw.trim();
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        RegExp(r'\s|\\').hasMatch(value) ||
        uri.port < 1 ||
        uri.port > 65535 ||
        value
            .split('/')
            .any(
              (p) => p == '.' || p == '..' || p.toLowerCase().contains('%2e'),
            )) {
      throw const FormatException(
        'Enter an HTTP or HTTPS server address without credentials, query or fragment.',
      );
    }
    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (path.contains('//')) {
      throw const FormatException('Invalid server path.');
    }
    if (!path.endsWith('/api/v1')) path = '$path/api/v1';
    if (timeoutSeconds < 5 || timeoutSeconds > 60) {
      throw const FormatException('Timeout must be between 5 and 60 seconds.');
    }
    return DeviceConfig._(uri.replace(path: path).toString(), timeoutSeconds);
  }
  const DeviceConfig._(this.baseUrl, this.timeoutSeconds);
  factory DeviceConfig.defaults() {
    const configured = String.fromEnvironment('API_BASE_URL');
    return DeviceConfig(
      configured.isNotEmpty
          ? configured
          : localServerUrl(
              web: kIsWeb,
              platform: defaultTargetPlatform,
              browserUri: Uri.base,
            ),
    );
  }
  static String localServerUrl({
    required bool web,
    required TargetPlatform platform,
    Uri? browserUri,
  }) {
    if (!web && platform == TargetPlatform.android) {
      return 'http://10.0.2.2:18081';
    }
    final host = web && browserUri?.host == 'localhost'
        ? 'localhost'
        : '127.0.0.1';
    return 'http://$host:18081';
  }

  final String baseUrl;
  final int timeoutSeconds;
  Map<String, dynamic> toJson() => {
    'baseUrl': baseUrl,
    'timeoutSeconds': timeoutSeconds,
  };
  factory DeviceConfig.fromJson(Map<String, dynamic> j) => DeviceConfig(
    j['baseUrl'] as String,
    timeoutSeconds: j['timeoutSeconds'] as int,
  );
}

abstract class LocalStore {
  Stream<String> get credentialChanges => const Stream<String>.empty();
  Future<String?> readCredential(String key) => read(key);
  Future<void> writeCredential(String key, String? value) => write(key, value);
  Future<String?> read(String key, {bool secret = true});
  Future<void> write(String key, String? value, {bool secret = true});
}

class MemoryStore extends LocalStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key, {bool secret = true}) async => values[key];
  @override
  Future<void> write(String key, String? value, {bool secret = true}) async {
    value == null ? values.remove(key) : values[key] = value;
  }
}

class DeviceStore extends LocalStore {
  DeviceStore({this.isWeb = kIsWeb});
  final bool isWeb;
  // Web sessions persist independently from the memory-only health-data cache.
  // This is browser local storage, not HttpOnly or encrypted credential storage.
  @override
  Future<String?> readCredential(String key) async {
    if (!isWeb) return read(key);
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs.getString(key);
  }

  @override
  Stream<String> get credentialChanges =>
      isWeb ? session_events.credentialChanges() : const Stream<String>.empty();
  @override
  Future<void> writeCredential(String key, String? value) =>
      write(key, value, secret: !isWeb);
  final _secure = const FlutterSecureStorage();
  final _memory = MemoryStore();
  @override
  Future<String?> read(String key, {bool secret = true}) async {
    if (isWeb && secret) return _memory.read(key);
    if (secret) return _secure.read(key: key);
    return (await SharedPreferences.getInstance()).getString(key);
  }

  @override
  Future<void> write(String key, String? value, {bool secret = true}) async {
    if (isWeb && secret) return _memory.write(key, value);
    if (secret) {
      if (value == null) {
        await _secure.delete(key: key);
      } else {
        await _secure.write(key: key, value: value);
      }
    } else {
      final prefs = await SharedPreferences.getInstance();
      if (value == null) {
        await prefs.remove(key);
      } else {
        await prefs.setString(key, value);
      }
    }
  }
}

class ApiException implements Exception {
  const ApiException(this.code, this.message, [this.status = 0]);
  final String code, message;
  final int status;
  @override
  String toString() => message;
}

class HealthApi {
  HealthApi(this.config, {http.Client? client})
    : client = client ?? createClient();
  final DeviceConfig config;
  final http.Client client;
  String? token;
  Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = Uri.parse('${config.baseUrl}$path')
        .replace(queryParameters: query);
    try {
      final request = http.Request(method, uri)
        ..headers['Accept'] = 'application/json'
        ..headers['X-Auth-Mode'] = 'bearer';
      if (token != null) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: config.timeoutSeconds));
      Map<String, dynamic> data = {};
      if (response.body.isNotEmpty) {
        try {
          data = jsonDecode(response.body) as Map<String, dynamic>;
        } catch (_) {
          throw ApiException(
            'INVALID_RESPONSE',
            'The server returned an invalid response.',
            response.statusCode,
          );
        }
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = data['error'] as Map<String, dynamic>? ?? {};
        throw ApiException(
          error['code']?.toString() ?? 'HTTP_ERROR',
          response.statusCode == 503
              ? 'This service is currently unavailable. Please try again later.'
              : error['message']?.toString() ??
                    'Request failed (${response.statusCode}).',
          response.statusCode,
        );
      }
      return data;
    } on TimeoutException {
      throw const ApiException(
        'TIMEOUT',
        'The server took too long. Your changes have not been confirmed. Try again.',
      );
    } on http.ClientException {
      throw const ApiException(
        'NETWORK',
        'Could not connect to the server. Check your connection and server settings.',
      );
    }
  }

  Future<List<Map<String, dynamic>>> all(
    String path, {
    Map<String, String>? query,
  }) async {
    final result = <Map<String, dynamic>>[];
    var cursor = '';
    final seen = <String>{};
    for (var page = 0; page < 100; page++) {
      final data = await send(
        'GET',
        path,
        query: {
          ...?query,
          'limit': '100',
          if (cursor.isNotEmpty) 'cursor': cursor,
        },
      );
      result.addAll(
        (data['items'] as List? ?? []).cast<Map<String, dynamic>>(),
      );
      cursor = data['next_cursor']?.toString() ?? '';
      if (cursor.isEmpty) return result;
      if (!seen.add(cursor)) {
        throw const ApiException(
          'PAGINATION',
          'The server returned a repeated page.',
        );
      }
    }
    throw const ApiException(
      'PAGINATION',
      'Too many records to load at once. Narrow the date range.',
    );
  }

  String mediaUrl(String raw) {
    final uri = Uri.parse(raw), base = Uri.parse(config.baseUrl);
    // The local backend advertises loopback; on an emulator it is reached via 10.0.2.2.
    if (!kIsWeb &&
        {'127.0.0.1', 'localhost', '10.0.2.2'}.contains(uri.host) &&
        {'127.0.0.1', 'localhost', '10.0.2.2'}.contains(base.host) &&
        uri.port == base.port) {
      return uri.replace(host: base.host).toString();
    }
    return raw;
  }

  Future<void> upload(String url, Uint8List bytes, String mime) async {
    final response = await client
        .put(
          Uri.parse(mediaUrl(url)),
          headers: {'Content-Type': mime},
          body: bytes,
        )
        .timeout(Duration(seconds: config.timeoutSeconds));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        'UPLOAD',
        'Image upload failed (${response.statusCode}).',
        response.statusCode,
      );
    }
  }

  Future<void> readiness() async {
    final uri = Uri.parse(config.baseUrl);
    final url = uri.replace(path: '${uri.path}/health/ready');
    final response = await client
        .get(url)
        .timeout(Duration(seconds: config.timeoutSeconds));
    if (response.statusCode != 200) {
      throw const ApiException('NOT_READY', 'The server is not ready.');
    }
  }
}
