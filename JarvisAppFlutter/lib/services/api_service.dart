import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'offline_assistant.dart';

class ApiService {
  ApiService();

  static const String _defaultUrl = String.fromEnvironment(
    'JARVIS_API_URL',
    defaultValue: 'http://127.0.0.1:8765',
  );
  // Set your deployed JARVIS HTTPS API URL in Connection settings.
  static String _baseUrl = _defaultUrl;
  static String _bearerToken = '';
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _tokenStorageKey = 'jarvis_api_bearer_token';
  static const String _historyKey = 'jarvis_standalone_history_v1';

  static Future<void> restoreBearerToken() async {
    _bearerToken = await _secureStorage.read(key: _tokenStorageKey) ?? '';
  }

  static String get baseUrl => _baseUrl;
  static bool get hasBearerToken => _bearerToken.isNotEmpty;

  static void setBaseUrl(String url) {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(normalized);
    if (parsed == null || !parsed.hasAuthority || parsed.host.isEmpty ||
        !const ['http', 'https'].contains(parsed.scheme)) {
      throw const FormatException('Enter a valid http:// or https:// API URL.');
    }
    final isLocal = const ['localhost', '127.0.0.1', '10.0.2.2'].contains(parsed.host);
    if (!isLocal && parsed.scheme != 'https') {
      throw const FormatException('Use HTTPS for a remote JARVIS API server.');
    }
    _baseUrl = normalized;
  }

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
    if (_bearerToken.isNotEmpty) headers['Authorization'] = 'Bearer $_bearerToken';
    return headers;
  }

  Future<Map<String, dynamic>> getJson(String path) async {
    final response = await http.get(Uri.parse('$_baseUrl$path'), headers: _headers)
        .timeout(const Duration(seconds: 30));
    final decoded = response.body.isEmpty ? <String, dynamic>{} :
        jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded['detail']?.toString() ?? 'HTTP ${response.statusCode}';
      throw Exception(detail);
    }
    return decoded;
  }

  Future<Map<String, dynamic>> postJson(String path, Map<String, dynamic> body) async {
    final response = await http.post(
      Uri.parse('$_baseUrl$path'),
      headers: _headers,
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 90));
    final decoded = response.body.isEmpty ? <String, dynamic>{} :
        jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final detail = decoded['detail']?.toString() ?? 'HTTP ${response.statusCode}';
      throw Exception(detail);
    }
    return decoded;
  }

  Future<void> _saveLocalMessage(String role, String content) async {
    try {
      final raw = await _secureStorage.read(key: _historyKey);
      final List<dynamic> rows = raw == null ? [] : (jsonDecode(raw) as List<dynamic>);
      rows.add({'role': role, 'content': content, 'created_at': DateTime.now().toUtc().toIso8601String()});
      final bounded = rows.length > 100 ? rows.sublist(rows.length - 100) : rows;
      await _secureStorage.write(key: _historyKey, value: jsonEncode(bounded));
    } catch (_) {
      // A local history write must never prevent a response.
    }
  }

  Future<List<Map<String, dynamic>>> _getLocalConversation() async {
    try {
      final raw = await _secureStorage.read(key: _historyKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  Future<String> checkConnection() async {
    final host = Uri.tryParse(_baseUrl)?.host;
    final isEmbedded = const ['127.0.0.1', 'localhost'].contains(host);
    try {
      final response = await http.get(Uri.parse('$_baseUrl/healthz'))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) {
        throw Exception('JARVIS backend responded with HTTP ${response.statusCode}.');
      }
      if (isEmbedded) {
        return 'On-device JARVIS backend is running. Forex is paper-only; external actions are disabled.';
      }
      final diagnostic = await http.get(Uri.parse('$_baseUrl/diagnostic'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      if (diagnostic.statusCode == 401) {
        throw Exception('Remote API is online, but its bearer token is missing or invalid.');
      }
      if (diagnostic.statusCode != 200) {
        throw Exception('Remote API diagnostic failed (HTTP ${diagnostic.statusCode}).');
      }
      return 'Remote JARVIS API and authenticated connection are working.';
    } on TimeoutException {
      throw Exception('Connection check timed out. On-device fallback remains available.');
    } on http.ClientException {
      throw Exception('Could not reach the backend. On-device fallback remains available.');
    }
  }

  Future<List<Map<String, dynamic>>> getConversation() async {
    try {
      final response = await http.get(Uri.parse('$_baseUrl/conversation'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final messages = (body['messages'] as List<dynamic>? ?? [])
            .whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList(growable: false);
        if (messages.isNotEmpty) return messages;
      }
    } catch (_) {
      // Continue with local conversation when the server is unavailable.
    }
    return _getLocalConversation();
  }

  Future<String> sendCommand(String command) async {
    final normalized = command.trim();
    if (normalized.isEmpty) return 'Please enter a message.';
    await _saveLocalMessage('user', normalized);

    final host = Uri.tryParse(_baseUrl)?.host;
    final isLoopback = const ['127.0.0.1', 'localhost'].contains(host);
    if (_baseUrl.isNotEmpty && (isLoopback || _bearerToken.isNotEmpty)) {
      try {
        final response = await http.post(
          Uri.parse('$_baseUrl/command'),
          headers: _headers,
          body: jsonEncode({'command': normalized}),
        ).timeout(const Duration(seconds: 4));
        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final answer = body['response']?.toString().trim() ?? '';
          if (answer.isNotEmpty) {
            await _saveLocalMessage('assistant', answer);
            return answer;
          }
        }
      } catch (_) {
        // Backend unavailable: immediately use the independent on-device assistant.
      }
    }

    final answer = 'STANDALONE MODE · ${await OfflineAssistant.respond(normalized)}';
    await _saveLocalMessage('assistant', answer);
    return answer;
  }
}
