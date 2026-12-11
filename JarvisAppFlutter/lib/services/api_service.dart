import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:http/http.dart' as http;

class ApiService {
  ApiService();

  // Supply the deployed HTTPS endpoint at build time, or enter it in Connection settings.
  // 10.0.2.2 is only the Android emulator host bridge; it never works on a physical phone.
  static const String _defaultUrl = String.fromEnvironment('JARVIS_API_URL', defaultValue: 'https://jarvis-mobile-api.beeniko33.workers.dev');
  static String _baseUrl = _defaultUrl;
  static String _bearerToken = '';
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _tokenStorageKey = 'jarvis_api_bearer_token';

  static Future<void> restoreBearerToken() async {
    _bearerToken = await _secureStorage.read(key: _tokenStorageKey) ?? '';
  }

  static String get baseUrl => _baseUrl;
  static bool get hasBearerToken => _bearerToken.isNotEmpty;

  static void setBaseUrl(String url) {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(normalized);
    if (parsed == null ||
        !parsed.hasAuthority ||
        parsed.host.isEmpty ||
        !const ['http', 'https'].contains(parsed.scheme)) {
      throw const FormatException('Enter a valid http:// or https:// API URL.');
    }
    final isLocal = const ['localhost', '127.0.0.1', '10.0.2.2'].contains(parsed.host);
    if (!isLocal && parsed.scheme != 'https') {
      throw const FormatException('Use HTTPS for a remote JARVIS API server.');
    }
    _baseUrl = normalized;
  }

  Future<String> checkConnection() async {
    if (_baseUrl.isEmpty) {
      throw Exception('Set your deployed JARVIS HTTPS API URL in Connection settings.');
    }
    try {
      final response = await http.get(Uri.parse('$_baseUrl/healthz'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw Exception('JARVIS server responded with HTTP ${response.statusCode}.');
      }
      final privateCheck = await http
          .get(Uri.parse('$_baseUrl/diagnostic'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (privateCheck.statusCode == 401) {
        throw Exception('API is online, but the bearer token is missing or invalid. Pair this device and save its token.');
      }
      if (privateCheck.statusCode != 200) {
        throw Exception('API is online, but its authenticated diagnostic failed (HTTP ${privateCheck.statusCode}).');
      }
      return 'JARVIS API and authenticated connection are working.';
    } on TimeoutException {
      throw Exception('Connection check timed out. Confirm the API URL and that the server is online.');
    } on http.ClientException {
      throw Exception('Could not reach this server. Check the URL and network connection.');
    }
  }

  /// Stored using Android Keystore-backed secure storage.
  static void setBearerToken(String token) {
    _bearerToken = token.trim();
    if (_bearerToken.isEmpty) {
      unawaited(_secureStorage.delete(key: _tokenStorageKey));
    } else {
      unawaited(_secureStorage.write(key: _tokenStorageKey, value: _bearerToken));
    }
  }

  Map<String, String> get _headers {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (_bearerToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_bearerToken';
    }
    return headers;
  }

  Future<List<Map<String, dynamic>>> getConversation() async {
    try {
      final response = await http
          .get(Uri.parse('$_baseUrl/conversation'), headers: _headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final messages = body['messages'] as List<dynamic>? ?? [];
        return messages
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
      }
      if (response.statusCode == 401) {
        throw Exception('Your JARVIS API token is missing or invalid. Pair this device again.');
      }
      if (response.statusCode == 503) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        throw Exception(body['detail']?.toString() ?? 'JARVIS conversation service is temporarily unavailable.');
      }
      throw Exception('Conversation history request failed (' +
          response.statusCode.toString() + ').');
    } on TimeoutException {
      throw Exception('Conversation history request timed out.');
    } on http.ClientException {
      throw Exception('Could not connect to the JARVIS conversation endpoint.');
    }
  }

  Future<String> sendCommand(String command) async {
    if (_baseUrl.isEmpty) {
      throw Exception('Set your deployed JARVIS HTTPS API URL in Connection settings.');
    }
    final uri = Uri.parse('$_baseUrl/command');
    final headers = _headers;

    late final http.Response response;
    try {
      response = await http
          .post(
            uri,
            headers: headers,
            body: jsonEncode({'command': command}),
          )
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      throw Exception('JARVIS API timed out after 90 seconds.');
    } on http.ClientException {
      throw Exception('Could not connect to JARVIS. Check the API URL and network.');
    }

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['response']?.toString() ?? 'No response from JARVIS.';
    }

    if (response.statusCode == 401) {
      throw Exception('Your JARVIS API token is missing or invalid. Pair this device again.');
    }
    if (response.statusCode == 503) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(body['detail']?.toString() ?? 'JARVIS AI is temporarily unavailable.');
    }
    throw Exception('JARVIS API request failed (' + response.statusCode.toString() + ').');
  }
}
