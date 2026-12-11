import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiService {
  ApiService();

  static const String _defaultUrl = 'http://10.0.2.2:8000';
  static String _baseUrl = _defaultUrl;
  static String _bearerToken = '';

  static String get baseUrl => _baseUrl;

  static void setBaseUrl(String url) {
    final normalized = url.trim().replaceAll(RegExp(r'/+$'), '');
    final parsed = Uri.tryParse(normalized);
    if (parsed == null ||
        !parsed.hasAuthority ||
        parsed.host.isEmpty ||
        !const ['http', 'https'].contains(parsed.scheme)) {
      throw const FormatException('Enter a valid http:// or https:// API URL.');
    }
    _baseUrl = normalized;
  }

  /// Kept in memory only; the app does not persist shared API credentials.
  static void setBearerToken(String token) {
    _bearerToken = token.trim();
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
      if (response.statusCode == 401 || response.statusCode == 503) {
        throw Exception('Conversation history requires a valid API token.');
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
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw Exception('JARVIS API timed out after 30 seconds.');
    } on http.ClientException {
      throw Exception('Could not connect to JARVIS. Check the API URL and network.');
    }

    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['response']?.toString() ?? 'No response from JARVIS.';
    }

    if (response.statusCode == 401 || response.statusCode == 503) {
      throw Exception('JARVIS authentication is required. Check Connection settings.');
    }
    throw Exception('JARVIS API request failed (' + response.statusCode.toString() + ').');
  }
}
