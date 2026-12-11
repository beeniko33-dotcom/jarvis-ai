import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../providers/assistant_provider.dart';
import '../services/api_service.dart';
import '../widgets/particle_orb.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final TextEditingController _commandController = TextEditingController();
  final TextEditingController _baseUrlController =
      TextEditingController(text: ApiService.baseUrl);
  final TextEditingController _tokenController = TextEditingController();
  final FlutterTts _flutterTts = FlutterTts();
  final SpeechToText _speech = SpeechToText();

  bool _isListening = false;
  bool _speechInitialized = false;
  bool _speechAvailable = false;
  bool _hasSavedToken = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initTts());
    unawaited(_restoreCredentialsAndConversation());
  }

  Future<void> _restoreCredentialsAndConversation() async {
    try {
      await ApiService.restoreBearerToken();
      if (!mounted) return;
      setState(() => _hasSavedToken = ApiService.hasBearerToken);
      await ref.read(assistantProvider.notifier).loadConversation();
    } catch (_) {
      // A missing secure-storage entry is normal on first launch.
    }
  }

  Future<void> _initTts() async {
    try {
      await _flutterTts.setLanguage('en-US');
      await _flutterTts.setSpeechRate(0.9);
    } catch (_) {
      // Text responses remain available when system speech is unavailable.
    }
  }

  Future<void> _startListening() async {
    try {
      if (!_speechInitialized) {
        _speechAvailable = await _speech.initialize(
          options: [SpeechToText.androidNoBluetooth],
          onStatus: (status) {
            if (!mounted) return;
            if (status == 'notListening' || status == 'done') {
              setState(() => _isListening = false);
            }
          },
        );
        _speechInitialized = true;
      }

      if (!mounted) return;
      if (!_speechAvailable) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Speech recognition is unavailable or microphone permission was denied.'),
          ),
        );
        return;
      }

      setState(() => _isListening = true);
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
          partialResults: true,
          cancelOnError: true,
        ),
        onResult: (result) {
          if (!mounted || result.recognizedWords.isEmpty) return;
          _commandController.value = TextEditingValue(
            text: result.recognizedWords,
            selection: TextSelection.collapsed(
              offset: result.recognizedWords.length,
            ),
          );
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() => _isListening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start voice input.')),
        );
      }
    }
  }

  Future<void> _stopListening() async {
    try {
      await _speech.stop();
    } finally {
      if (mounted) setState(() => _isListening = false);
    }
  }

  Future<void> _sendCommand() async {
    final command = _commandController.text.trim();
    if (command.isEmpty || ref.read(assistantProvider).isLoading) return;

    await ref.read(assistantProvider.notifier).sendCommand(command);
    if (!mounted) return;

    _commandController.clear();
    final response = ref.read(assistantProvider).response;
    if (response.isNotEmpty) {
      try {
        await _flutterTts.speak(response);
      } catch (_) {
        // Keep the text response usable if TTS fails.
      }
    }
  }

  Future<void> _testConnection() async {
    try {
      ApiService.setBaseUrl(_baseUrlController.text);
      final result = await ApiService().checkConnection();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result)));
      if (mounted) unawaited(ref.read(assistantProvider.notifier).loadConversation());
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  void _saveEndpoint(String value) {
    try {
      ApiService.setBaseUrl(value);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('JARVIS API address updated.')),
      );
      unawaited(ref.read(assistantProvider.notifier).loadConversation());
    } on FormatException catch (error) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }

  @override
  void dispose() {
    _commandController.dispose();
    _baseUrlController.dispose();
    _tokenController.dispose();
    unawaited(_speech.cancel());
    unawaited(_flutterTts.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(assistantProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('JARVIS AI'),
        elevation: 0,
        backgroundColor: Colors.black,
      ),
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  const Positioned.fill(child: ParticleOrb()),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'JARVIS Personal Assistant',
                          style: TextStyle(
                            color: Colors.cyanAccent,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white12,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Text(
                            state.status,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white12,
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(24),
                      topRight: Radius.circular(24),
                    ),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      ExpansionTile(
                        title: const Text(
                          'Connection settings',
                          style: TextStyle(color: Colors.white),
                        ),
                        iconColor: Colors.cyanAccent,
                        collapsedIconColor: Colors.white70,
                        children: [
                          TextField(
                            controller: _baseUrlController,
                            keyboardType: TextInputType.url,
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'JARVIS API URL',
                              hintText: 'https://your-deployed-api.example',
                              labelStyle: TextStyle(color: Colors.white70),
                            ),
                            onSubmitted: _saveEndpoint,
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _testConnection,
                              icon: const Icon(Icons.wifi_tethering),
                              label: const Text('Test API connection'),
                            ),
                          ),
                          TextField(
                            controller: _tokenController,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            style: const TextStyle(color: Colors.white),
                            decoration: const InputDecoration(
                              labelText: 'API bearer token (required)',
                              hintText: _hasSavedToken ? 'A token is saved securely on this device' : 'Paste the token from secure pairing',
                              labelStyle: TextStyle(color: Colors.white70),
                            ),
                            onChanged: ApiService.setBearerToken,
                            onSubmitted: (_) =>
                                unawaited(ref.read(assistantProvider.notifier).loadConversation()),
                          ),
                          const SizedBox(height: 8),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Use your deployed HTTPS API address. Emulator-only 10.0.2.2 will not work on a physical phone. The bearer token is stored in Android secure storage.',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      TextField(
                        controller: _commandController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Say something to JARVIS...',
                          hintStyle: const TextStyle(color: Colors.white54),
                          prefixIcon: const Icon(
                            Icons.mic,
                            color: Colors.cyanAccent,
                          ),
                          filled: true,
                          fillColor: Colors.white10,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendCommand(),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              icon: Icon(
                                _isListening ? Icons.mic : Icons.mic_none,
                              ),
                              label: Text(
                                _isListening ? 'Listening...' : 'Voice Input',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    _isListening ? Colors.red : Colors.cyanAccent,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 16),
                              ),
                              onPressed: state.isLoading
                                  ? null
                                  : () {
                                      if (_isListening) {
                                        unawaited(_stopListening());
                                      } else {
                                        unawaited(_startListening());
                                      }
                                    },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 3,
                            child: ElevatedButton.icon(
                              icon: const Icon(Icons.send),
                              label: const Text('Send Command'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.cyanAccent,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 16),
                              ),
                              onPressed: state.isLoading ? null : _sendCommand,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (state.isLoading)
                        const LinearProgressIndicator(
                          color: Colors.cyanAccent,
                        ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Latest response',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          state.response.isEmpty
                              ? 'Awaiting command...'
                              : state.response,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Session log',
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.7),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 120,
                        child: ListView.builder(
                          itemCount: state.history.length,
                          itemBuilder: (context, index) {
                            return Text(
                              state.history[index],
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
