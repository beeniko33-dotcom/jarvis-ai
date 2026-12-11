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
    try {
      final response = await http.get(Uri.parse('$_baseUrl/healthz')).timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) throw Exception('JARVIS server responded with HTTP ${response.statusCode}.');
      final privateCheck = await http.get(Uri.parse('$_baseUrl/diagnostic'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (privateCheck.statusCode == 401) {
        throw Exception('API is online, but the bearer token is missing or invalid. Standalone mode is still available.');
      }
      if (privateCheck.statusCode != 200) {
        throw Exception('API is online, but its authenticated diagnostic failed (HTTP ${privateCheck.statusCode}). Standalone mode is still available.');
      }
      return 'JARVIS cloud AI and authenticated connection are working. Standalone mode is also available.';
    } on TimeoutException {
      throw Exception('Connection check timed out. Standalone mode remains available.');
    } on http.ClientException {
      throw Exception('Could not reach the cloud server. Standalone mode remains available.');
    }
  }

  Future<List<Map<String, dynamic>>> getConversation() async {
    try {
      final response = await http.get(Uri.parse('$_baseUrl/conversation'), headers: _headers)
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final messages = (body['messages'] as List<dynamic>? ?? [])
            .whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList(growable: false);
        return messages;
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

    // Keep the cloud request bounded. If it is unreachable, the local assistant
    // answers on-device instead of leaving the UI stuck or timing out indefinitely.
    final isLoopback = const ['127.0.0.1', 'localhost'].contains(Uri.tryParse(_baseUrl)?.host);\n    if (_baseUrl.isNotEmpty && (isLoopback || _bearerToken.isNotEmpty)) {
      try {
        final response = await http.post(
          Uri.parse('$_baseUrl/command'),
          headers: _headers,
          body: jsonEncode({'command': normalized}),
        ).timeout(const Duration(seconds: 7));

        if (response.statusCode == 200) {
          final body = jsonDecode(response.body) as Map<String, dynamic>;
          final answer = body['response']?.toString().trim() ?? '';
          if (answer.isNotEmpty) {
            await _saveLocalMessage('assistant', answer);
            return answer;
          }
        }
        // 401/429/5xx and unexpected payloads deliberately fall through to local mode.
      } catch (_) {
        // Network failure or model timeout: use the standalone assistant.
      }
    }

    final localAnswer = await OfflineAssistant.respond(normalized);
    final answer = 'STANDALONE MODE · $localAnswer';
    await _saveLocalMessage('assistant', answer);
    return answer;
  }
}
