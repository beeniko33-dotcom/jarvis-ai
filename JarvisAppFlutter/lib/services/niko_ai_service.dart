import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Authenticated bridge to the Niko AI QA runtime.
///
/// Only the Supabase publishable key is included in the client. The service
/// role key and all model-provider credentials remain server-side.
class NikoAiService {
  static const String _supabaseUrl = String.fromEnvironment(
    'NIKO_SUPABASE_URL',
    defaultValue: 'https://guvszwxvmitdvykvtsnc.supabase.co',
  );
  static const String _publishableKey = String.fromEnvironment(
    'NIKO_SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_N_nE9v1zaBLOy2qyoDCN4w_jaJWMinK',
  );
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _accessKey = 'niko_access_token_v1';
  static const String _refreshKey = 'niko_refresh_token_v1';
  static const String _conversationKey = 'niko_conversation_id_v1';

  final http.Client _client;
  String _accessToken = '';
  String _refreshToken = '';
  String _conversationId = '';

  NikoAiService({http.Client? client}) : _client = client ?? http.Client();

  bool get isSignedIn => _accessToken.isNotEmpty;
  String get conversationId => _conversationId;

  Uri _uri(String path) => Uri.parse('$_supabaseUrl$path');

  Map<String, String> get _headers => {
        'apikey': _publishableKey,
        'content-type': 'application/json',
        if (_accessToken.isNotEmpty) 'authorization': 'Bearer $_accessToken',
      };

  Future<void> restoreSession() async {
    _accessToken = await _storage.read(key: _accessKey) ?? '';
    _refreshToken = await _storage.read(key: _refreshKey) ?? '';
    _conversationId = await _storage.read(key: _conversationKey) ?? '';
    if (_accessToken.isEmpty && _refreshToken.isNotEmpty) {
      await _refreshSession();
    }
  }

  Future<void> signIn(String email, String password) async {
    final response = await _client
        .post(
          _uri('/auth/v1/token?grant_type=password'),
          headers: {'apikey': _publishableKey, 'content-type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 20));
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Sign-in failed (${response.statusCode}).'));
    }
    await _saveSession(body);
  }

  Future<void> signOut() async {
    try {
      if (_accessToken.isNotEmpty) {
        await _client
            .post(_uri('/auth/v1/logout'), headers: _headers)
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {
      // Local credentials are cleared even if the remote logout endpoint fails.
    }
    _accessToken = '';
    _refreshToken = '';
    _conversationId = '';
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _conversationKey);
  }

  Future<void> _saveSession(Map<String, dynamic> body) async {
    final access = body['access_token']?.toString() ?? '';
    final refresh = body['refresh_token']?.toString() ?? '';
    if (access.isEmpty || refresh.isEmpty) {
      throw Exception('Supabase did not return a complete login session.');
    }
    _accessToken = access;
    _refreshToken = refresh;
    await _storage.write(key: _accessKey, value: access);
    await _storage.write(key: _refreshKey, value: refresh);
  }

  Future<void> _refreshSession() async {
    if (_refreshToken.isEmpty) throw Exception('Your Niko session expired. Sign in again.');
    final response = await _client
        .post(
          _uri('/auth/v1/token?grant_type=refresh_token'),
          headers: {'apikey': _publishableKey, 'content-type': 'application/json'},
          body: jsonEncode({'refresh_token': _refreshToken}),
        )
        .timeout(const Duration(seconds: 15));
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      await signOut();
      throw Exception('Your Niko session expired. Please sign in again.');
    }
    await _saveSession(body);
  }

  Future<bool> validateSession() async {
    if (_accessToken.isEmpty) return false;
    var response = await _client
        .get(_uri('/auth/v1/user'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(_uri('/auth/v1/user'), headers: _headers)
          .timeout(const Duration(seconds: 12));
    }
    if (response.statusCode != 200) {
      await signOut();
      return false;
    }
    return true;
  }

  Future<bool> checkFreeProvider() async {
    var response = await _client
        .get(
          _uri('/functions/v1/niko-api/v1/ai/providers'),
          headers: _headers,
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(
            _uri('/functions/v1/niko-api/v1/ai/providers'),
            headers: _headers,
          )
          .timeout(const Duration(seconds: 15));
    }
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko provider check failed (${response.statusCode}).'));
    }
    final providers = body['providers'];
    if (providers is! List) return false;
    return providers.any((item) =>
        item is Map && item['tier'] == 'free' && item['enabled'] == true);
  }

  Future<Map<String, dynamic>> getRuntimeStatus() async {
    var response = await _client
        .get(_uri('/functions/v1/niko-api/v1/self'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(_uri('/functions/v1/niko-api/v1/self'), headers: _headers)
          .timeout(const Duration(seconds: 15));
    }
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko runtime status failed (${response.statusCode}).'));
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> getTasks() async {
    var response = await _client
        .get(_uri('/functions/v1/niko-api/v1/tasks'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(_uri('/functions/v1/niko-api/v1/tasks'), headers: _headers)
          .timeout(const Duration(seconds: 15));
    }
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko task list failed (${response.statusCode}).'));
    }
    final rows = body['tasks'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getMemories() async {
    var response = await _client
        .get(_uri('/functions/v1/niko-api/v1/memories'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(_uri('/functions/v1/niko-api/v1/memories'), headers: _headers)
          .timeout(const Duration(seconds: 15));
    }
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko memory list failed (${response.statusCode}).'));
    }
    final rows = body['memories'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getTools() async {
    var response = await _client
        .get(_uri('/functions/v1/niko-api/v1/tools'), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client
          .get(_uri('/functions/v1/niko-api/v1/tools'), headers: _headers)
          .timeout(const Duration(seconds: 15));
    }
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko tools status failed (${response.statusCode}).'));
    }
    final tools = body['tools'];
    if (tools is! List) return [];
    return tools.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<String> sendMessage(
    String message, {
    String agentKey = 'niko-orchestrator',
    bool specialistPanel = false,
  }) async {
    final normalized = message.trim();
    if (normalized.isEmpty) return 'Enter a message first.';
    if (_accessToken.isEmpty) throw Exception('Sign in to your Niko workspace first.');

    Future<http.StreamedResponse> send() async {
      final request = http.Request(
        'POST',
        _uri('/functions/v1/niko-api/v1/ai/chat/stream'),
      );
      request.headers.addAll({
        ..._headers,
        'accept': 'text/event-stream',
        'x-idempotency-key': _newRequestId(),
      });
      request.body = jsonEncode({
        'message': normalized,
        'agent_key': agentKey,
        if (_conversationId.isNotEmpty) 'conversation_id': _conversationId,
        if (specialistPanel) 'mode': 'specialist_panel',
      });
      return _client.send(request).timeout(const Duration(seconds: 20));
    }

    var response = await send();
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await send();
    }
    if (response.statusCode != 200) {
      final raw = await response.stream.bytesToString();
      final body = _decodeBody(raw);
      throw Exception(_message(body, 'Niko request failed (${response.statusCode}).'));
    }

    final returnedConversation = response.headers['x-niko-conversation-id'];
    if (returnedConversation != null && returnedConversation.isNotEmpty) {
      _conversationId = returnedConversation;
      await _storage.write(key: _conversationKey, value: _conversationId);
    }

    final raw = await response.stream
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 60));
    final answer = StringBuffer();
    for (final event in raw.split(RegExp(r'\r?\n\r?\n'))) {
      for (final line in event.split(RegExp(r'\r?\n'))) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data.isEmpty || data == '[DONE]') continue;
        try {
          final payload = jsonDecode(data);
          if (payload is Map<String, dynamic>) {
            final delta = payload['delta'];
            if (delta is String) answer.write(delta);
            final error = payload['error'];
            if (error is String && error.isNotEmpty) {
              throw Exception(error);
            }
          }
        } on FormatException {
          // Ignore SSE comments or non-JSON event lines.
        }
      }
    }
    final result = answer.toString().trim();
    if (result.isEmpty) {
      throw Exception('Niko returned an empty response. Check provider availability and try again.');
    }
    return result;
  }

  static Map<String, dynamic> _decodeBody(String raw) {
    try {
      final value = jsonDecode(raw);
      if (value is Map<String, dynamic>) return value;
      return {'data': value};
    } catch (_) {
      return {'message': raw};
    }
  }

  static String _message(Map<String, dynamic> body, String fallback) {
    final value = body['msg'] ?? body['message'] ?? body['error_description'] ?? body['detail'] ?? body['error'];
    final message = value?.toString().trim() ?? '';
    return message.isEmpty ? fallback : message;
  }

  static String _newRequestId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return 'niko-$now-${now.hashCode.abs()}';
  }

  void dispose() => _client.close();
}
