import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Deterministic local fallback. No shell, financial, device-control or network actions.
class OfflineAssistant {
  static const _storage = FlutterSecureStorage();
  static const _notesKey = 'jarvis_standalone_notes_v1';

  static Future<String> respond(String input) async {
    final text = input.trim();
    final lower = text.toLowerCase();
    if (lower.isEmpty) return 'Tell me what you need help with.';
    if (RegExp(r'^(hi|hello|hey|good morning|good afternoon|good evening)\b').hasMatch(lower)) {
      final hour = DateTime.now().hour;
      return '${hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening'}. JARVIS standalone mode is ready.';
    }
    if (RegExp(r'\b(time|what time)\b').hasMatch(lower)) {
      final now = DateTime.now();
      final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
      return 'Your device time is $h:${now.minute.toString().padLeft(2, '0')} ${now.hour < 12 ? 'AM' : 'PM'}.';
    }
    if (RegExp(r'\b(date|today|what day)\b').hasMatch(lower)) {
      final now = DateTime.now();
      const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
      const months = ['January','February','March','April','May','June','July','August','September','October','November','December'];
      return 'Today is ${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}, ${now.year}.';
    }
    final remember = RegExp(r'^(?:remember|save note|note)[: ]+(.+)$', caseSensitive: false).firstMatch(text);
    if (remember != null) {
      final notes = await _readNotes();
      notes.add({'text': remember.group(1)!.trim(), 'savedAt': DateTime.now().toIso8601String()});
      await _storage.write(key: _notesKey, value: jsonEncode(notes));
      return 'Saved securely on this device.';
    }
    if (lower.contains('show notes') || lower.contains('list notes') || lower == 'my notes') {
      final notes = await _readNotes();
      if (notes.isEmpty) return 'You have no saved notes on this device yet.';
      return 'Your local notes:\n' + notes.asMap().entries.map((e) => '${e.key + 1}. ${e.value['text']}').join('\n');
    }
    if (lower.startsWith('clear notes') || lower.startsWith('delete all notes')) {
      await _storage.delete(key: _notesKey);
      return 'Local notes cleared from this device.';
    }
    final arithmetic = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*([+*/-])\s*(-?\d+(?:\.\d+)?)\s*[?=]?\s*$').firstMatch(text);
    if (arithmetic != null) {
      final a = double.parse(arithmetic.group(1)!);
      final b = double.parse(arithmetic.group(3)!);
      final op = arithmetic.group(2)!;
      if (op == '/' && b == 0) return 'Division by zero is undefined.';
      final value = switch (op) { '+' => a + b, '-' => a - b, '*' => a * b, '/' => a / b, _ => 0.0 };
      return 'The answer is ${value == value.roundToDouble() ? value.toInt() : value}.';
    }
    if (RegExp(r'\b(forex|trade|trading|payment|transfer money|buy|sell|unlock|shutdown|reboot|execute command)\b').hasMatch(lower)) {
      return 'No action was taken. Standalone mode cannot execute financial, device or external actions. Forex remains paper-only.';
    }
    if (lower.contains('help') || lower.contains('what can you do')) {
      return 'I can handle notes, date/time, simple calculations and built-in guidance offline. Open-ended AI and external services need optional providers.';
    }
    return 'I am running locally. I can currently handle notes, date/time and simple calculations. Open-ended reasoning needs an optional AI model/provider.';
  }

  static Future<List<Map<String, dynamic>>> _readNotes() async {
    final raw = await _storage.read(key: _notesKey);
    if (raw == null) return [];
    try {
      return (jsonDecode(raw) as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }
}
