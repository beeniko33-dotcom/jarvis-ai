import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

/// Authenticated mobile bridge to the isolated Niko tenant QA runtime.
/// Only the publishable Supabase key is embedded; service-role and provider
/// credentials remain server-side. External execution and paid inference stay
/// governed by the server-side runtime controls.
class NikoAiService {
  static const String _supabaseUrl = 'https://scommhzjwrakbfacvfta.supabase.co';
  static const String _publishableKey = 'sb_publishable_Sw7LvCtYmlwf9FLLTVU1mg_HIMbDYq-';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _accessKey = 'niko_access_token_v1';
  static const String _refreshKey = 'niko_refresh_token_v1';
  static const String _conversationKey = 'niko_conversation_id_v1';
  static const String _tenantKey = 'niko_active_tenant_id_v1';

  final http.Client _client;
  String _accessToken = '';
  String _refreshToken = '';
  String _conversationId = '';
  String _tenantId = '';

  NikoAiService({http.Client? client}) : _client = client ?? http.Client();

  bool get isSignedIn => _accessToken.isNotEmpty;
  String get conversationId => _conversationId;
  String get tenantId => _tenantId;

  Uri _authUri(String path) => Uri.parse('$_supabaseUrl$path');
  Uri _apiUri(String path, [Map<String, String>? query]) =>
      Uri.parse('$_supabaseUrl/functions/v1/niko-tenant-api/$path')
          .replace(queryParameters: query);

  Map<String, String> get _headers => {
        'apikey': _publishableKey,
        'content-type': 'application/json',
        if (_accessToken.isNotEmpty) 'authorization': 'Bearer $_accessToken',
      };

  Future<void> restoreSession() async {
    _accessToken = await _storage.read(key: _accessKey) ?? '';
    _refreshToken = await _storage.read(key: _refreshKey) ?? '';
    _conversationId = await _storage.read(key: _conversationKey) ?? '';
    _tenantId = await _storage.read(key: _tenantKey) ?? '';
    if (_accessToken.isEmpty && _refreshToken.isNotEmpty) {
      await _refreshSession();
    }
  }

  Future<void> signIn(String email, String password) async {
    final response = await _client
        .post(
          _authUri('/auth/v1/token?grant_type=password'),
          headers: {'apikey': _publishableKey, 'content-type': 'application/json'},
          body: jsonEncode({'email': email.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 20));
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Sign-in failed (${response.statusCode}).'));
    }
    await _saveSession(body);
    await _loadActiveTenant();
  }

  Future<void> signOut() async {
    try {
      if (_accessToken.isNotEmpty) {
        await _client
            .post(_authUri('/auth/v1/logout'), headers: _headers)
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {
      // Local credentials are cleared even if remote logout is unavailable.
    }
    _accessToken = '';
    _refreshToken = '';
    _conversationId = '';
    _tenantId = '';
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _conversationKey);
    await _storage.delete(key: _tenantKey);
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
          _authUri('/auth/v1/token?grant_type=refresh_token'),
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

  Future<http.Response> _apiGet(String path, [Map<String, String>? query]) async {
    var response = await _client.get(_apiUri(path, query), headers: _headers)
        .timeout(const Duration(seconds: 18));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client.get(_apiUri(path, query), headers: _headers)
          .timeout(const Duration(seconds: 18));
    }
    return response;
  }

  Future<Map<String, dynamic>> _apiPost(String path, Map<String, dynamic> body) async {
    var response = await _client.post(
      _apiUri(path),
      headers: {..._headers, 'x-idempotency-key': _newRequestId()},
      body: jsonEncode(body),
    ).timeout(const Duration(seconds: 25));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client.post(
        _apiUri(path),
        headers: {..._headers, 'x-idempotency-key': _newRequestId()},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 25));
    }
    final payload = _decodeBody(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(_message(payload, 'Niko request failed (${response.statusCode}).'));
    }
    return payload;
  }

  Future<void> _loadActiveTenant() async {
    final response = await _apiGet('tenants');
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Could not load your Niko workspaces (${response.statusCode}).'));
    }
    final rows = body['tenants'];
    final active = rows is List
        ? rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).firstWhere(
              (row) => row['status'] == 'active' && row['id'] is String,
              orElse: () => <String, dynamic>{},
            )
        : <String, dynamic>{};
    final id = active['id']?.toString() ?? '';
    if (id.isEmpty) {
      _tenantId = '';
      await _storage.delete(key: _tenantKey);
      throw Exception('Your Niko account has no active workspace membership in this QA environment.');
    }
    if (_tenantId.isNotEmpty && _tenantId != id) {
      _conversationId = '';
      await _storage.delete(key: _conversationKey);
    }
    _tenantId = id;
    await _storage.write(key: _tenantKey, value: id);
  }

  Future<bool> validateSession() async {
    if (_accessToken.isEmpty) return false;
    var response = await _client.get(_authUri('/auth/v1/user'), headers: _headers)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      response = await _client.get(_authUri('/auth/v1/user'), headers: _headers)
          .timeout(const Duration(seconds: 12));
    }
    if (response.statusCode != 200) {
      await signOut();
      return false;
    }
    await _loadActiveTenant();
    return true;
  }

  Future<bool> checkFreeProvider() async {
    if (_tenantId.isEmpty) await _loadActiveTenant();
    final response = await _apiGet('models', {'tenant_id': _tenantId});
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko model check failed (${response.statusCode}).'));
    }
    final providers = body['providers'];
    if (providers is! List) return false;
    return providers.any((provider) =>
        provider is Map &&
        provider['enabled'] == true &&
        provider['spend_enabled'] == false &&
        provider['models'] is List &&
        (provider['models'] as List).any((model) =>
            model is Map && model['selectable'] == true));
  }

  Future<Map<String, dynamic>> getRuntimeStatus() async {
    final response = await _apiGet('self');
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) {
      throw Exception(_message(body, 'Niko runtime status failed (${response.statusCode}).'));
    }
    return body;
  }

  Future<List<Map<String, dynamic>>> getTasks() async {
    if (_tenantId.isEmpty) await _loadActiveTenant();
    final response = await _apiGet('tasks', {'tenant_id': _tenantId});
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) throw Exception(_message(body, 'Niko task list unavailable.'));
    final rows = body['tasks'];
    return rows is List
        ? rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
        : [];
  }

  Future<List<Map<String, dynamic>>> getMemories() async {
    if (_tenantId.isEmpty) await _loadActiveTenant();
    final response = await _apiGet('memories', {'tenant_id': _tenantId});
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) throw Exception(_message(body, 'Niko memory list unavailable.'));
    final rows = body['memories'];
    return rows is List
        ? rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList()
        : [];
  }

  Future<List<Map<String, dynamic>>> getTools() async {
    if (_tenantId.isEmpty) await _loadActiveTenant();
    final response = await _apiGet('tools', {'tenant_id': _tenantId});
    final body = _decodeBody(response.body);
    if (response.statusCode != 200) throw Exception(_message(body, 'Niko connector list unavailable.'));
    final rows = body['connections'];
    return rows is List
        ? rows.whereType<Map>().map((row) {
            final item = Map<String, dynamic>.from(row);
            item['connected'] = item['status'] == 'connected';
            return item;
          }).toList()
        : [];
  }

  Future<void> _ensureConversation() async {
    if (_tenantId.isEmpty) await _loadActiveTenant();
    if (_conversationId.isNotEmpty) return;
    final result = await _apiPost('conversations', {
      'tenant_id': _tenantId,
      'title': 'Niko mobile workspace',
    });
    final conversation = result['conversation'];
    final id = conversation is Map ? conversation['id']?.toString() ?? '' : '';
    if (id.isEmpty) throw Exception('Niko could not create a workspace conversation.');
    _conversationId = id;
    await _storage.write(key: _conversationKey, value: id);
  }

  Future<String> sendMessage(
    String message, {
    String agentKey = 'niko-orchestrator',
    bool specialistPanel = false,
  }) async {
    final normalized = message.trim();
    if (normalized.isEmpty) return 'Enter a message first.';
    if (_accessToken.isEmpty) throw Exception('Sign in to your Niko workspace first.');
    await _ensureConversation();

    final prompt = specialistPanel
        ? 'Please delegate this goal to the Niko specialist team, prepare a bounded work plan, and report its approval and execution status: $normalized'
        : normalized;
    final request = http.Request('POST', _apiUri('chat'));
    request.headers.addAll({
      ..._headers,
      'accept': 'text/event-stream, application/json',
      'x-idempotency-key': _newRequestId(),
    });
    request.body = jsonEncode({
      'tenant_id': _tenantId,
      'conversation_id': _conversationId,
      'message': prompt,
      'stream': true,
    });

    var response = await _client.send(request).timeout(const Duration(seconds: 25));
    if (response.statusCode == 401 && _refreshToken.isNotEmpty) {
      await _refreshSession();
      final retry = http.Request('POST', _apiUri('chat'));
      retry.headers.addAll({
        ..._headers,
        'accept': 'text/event-stream, application/json',
        'x-idempotency-key': _newRequestId(),
      });
      retry.body = request.body;
      response = await _client.send(retry).timeout(const Duration(seconds: 25));
    }

    final raw = await response.stream.bytesToString().timeout(const Duration(seconds: 65));
    final contentType = response.headers['content-type'] ?? '';
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = _decodeBody(raw);
      throw Exception(_message(body, 'Niko request failed (${response.statusCode}).'));
    }

    if (contentType.contains('application/json') || response.statusCode == 202) {
      final body = _decodeBody(raw);
      final assistant = body['assistant_message'];
      final answer = assistant is Map ? assistant['content']?.toString().trim() ?? '' : '';
      if (answer.isNotEmpty) return answer;
      if (body['execution'] == 'queued_not_started') {
        return 'Your specialist work was queued but has not started. Check the dispatch blockers and approvals before execution.';
      }
      throw Exception('Niko returned an empty response.');
    }

    final answer = StringBuffer();
    for (final event in raw.split(RegExp(r'\r?\n\r?\n'))) {
      String eventName = '';
      final dataLines = <String>[];
      for (final line in event.split(RegExp(r'\r?\n'))) {
        if (line.startsWith('event:')) eventName = line.substring(6).trim();
        if (line.startsWith('data:')) dataLines.add(line.substring(5).trim());
      }
      if (dataLines.isEmpty) continue;
      final data = dataLines.join('\n');
      try {
        final payload = jsonDecode(data);
        if (payload is Map) {
          if (eventName == 'delta' && payload['text'] is String) {
            answer.write(payload['text']);
          } else if (eventName == 'error') {
            throw Exception(payload['error']?.toString() ?? 'Niko stream failed.');
          }
        }
      } on FormatException {
        // Ignore non-JSON SSE comments.
      }
    }
    final result = answer.toString().trim();
    if (result.isEmpty) {
      throw Exception('Niko returned no streamed answer. Provider inference may be disabled by QA policy.');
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
