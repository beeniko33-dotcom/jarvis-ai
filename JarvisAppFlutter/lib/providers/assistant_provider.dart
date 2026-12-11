import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/assistant_state.dart';
import '../services/api_service.dart';

final assistantProvider =
    StateNotifierProvider<AssistantNotifier, AssistantState>(
  (ref) => AssistantNotifier(),
);

class AssistantNotifier extends StateNotifier<AssistantState> {
  AssistantNotifier() : super(AssistantState.initial());

  final ApiService _apiService = ApiService();

  void addToolResult(String label, String content) {
    final result = content.trim();
    if (result.isEmpty) return;
    state = state.copyWith(
      response: result,
      status: '$label completed',
      history: [...state.history, 'JARVIS: $label\\n$result'],
    );
  }

  Future<void> loadConversation() async {
    try {
      final messages = await _apiService.getConversation();
      final history = messages.map((message) {
        final role = message['role'] == 'user' ? 'You' : 'JARVIS';
        return '$role: ${message['content'] ?? ''}';
      }).toList(growable: false);
      state = state.copyWith(history: history);
    } catch (_) {
      // History is optional; a token or backend can be configured later.
    }
  }

  Future<void> sendCommand(String command) async {
    final normalized = command.trim();
    if (normalized.isEmpty || state.isLoading) return;

    state = state.copyWith(
      status: 'Sending to JARVIS…',
      isLoading: true,
      history: [...state.history, 'You: $normalized'],
    );

    try {
      final response = await _apiService.sendCommand(normalized);
      state = state.copyWith(
        response: response,
        status: 'Response received from JARVIS',
        isLoading: false,
        history: [...state.history, 'JARVIS: $response'],
      );
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      state = state.copyWith(
        response: message,
        status: 'JARVIS request failed',
        isLoading: false,
        history: [...state.history, 'Error: $message'],
      );
    }
  }
}
