import 'package:flutter/services.dart';

class NikoCreatorEngine {
  static const MethodChannel _channel = MethodChannel('com.niko.jarvis/creator');

  static Future<String> generateVideo({required String title, required String script}) async {
    final result = await _channel.invokeMethod<String>('generateVideo', {'title': title, 'script': script});
    if (result == null || result.isEmpty) {
      throw PlatformException(code: 'EMPTY_RESULT', message: 'The local renderer returned no video path.');
    }
    return result;
  }

  static Future<void> shareVideo(String path) async {
    await _channel.invokeMethod<void>('shareVideo', {'path': path});
  }

  static Future<void> readAloud(String text) async {
    if (text.trim().isEmpty) return;
    await _channel.invokeMethod<void>('readAloud', {'text': text});
  }
}
