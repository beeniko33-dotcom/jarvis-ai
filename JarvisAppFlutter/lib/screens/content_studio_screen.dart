import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_tts/flutter_tts.dart';

class ContentStudioScreen extends StatefulWidget {
  final String? initialPrompt;
  const ContentStudioScreen({super.key, this.initialPrompt});
  @override
  State<ContentStudioScreen> createState() => _ContentStudioScreenState();
}

class _ContentStudioScreenState extends State<ContentStudioScreen> {
  static const _types = ['Social post', 'Blog article', 'Email', 'Video script', 'Product description', 'SEO outline', 'Story', 'Lesson plan', 'Podcast outline', 'Image prompt', 'Video-generation prompt', 'Code specification'];
  final _topic = TextEditingController();
  final _audience = TextEditingController();
  final _details = TextEditingController();
  final _output = TextEditingController();
  final _tts = FlutterTts();
  static const _storage = FlutterSecureStorage();
  static const _draftsKey = 'jarvis_content_drafts_v1';
  String _type = _types.first;
  String _tone = 'Clear and engaging';
  bool _speaking = false;
  bool _previewRunning = false;
  int _previewScene = 0;
  Timer? _previewTimer;

  List<String> get _scenes {
    final topic = _topic.text.trim().isEmpty ? 'Your idea' : _topic.text.trim();
    return [
      'HOOK · Introduce $topic with a memorable question.',
      'PROBLEM · Show the challenge your audience wants to solve.',
      'SOLUTION · Explain three useful points with clear examples.',
      'TAKEAWAY · Summarize the lesson and give viewers one next step.',
    ];
  }

  @override
  void initState() {
    super.initState();
    _tts.setStartHandler(() { if (mounted) setState(() => _speaking = true); });
    _tts.setCompletionHandler(() { if (mounted) setState(() => _speaking = false); });
    _tts.setCancelHandler(() { if (mounted) setState(() => _speaking = false); });
    final prompt = widget.initialPrompt?.trim() ?? '';
    if (prompt.isNotEmpty) {
      final lower = prompt.toLowerCase();
      if (lower.contains('email')) _type = 'Email';
      else if (lower.contains('blog') || lower.contains('article')) _type = 'Blog article';
      else if (lower.contains('video script') || lower.contains('youtube')) _type = 'Video script';
      else if (lower.contains('product description')) _type = 'Product description';
      else if (lower.contains('seo')) _type = 'SEO outline';
      else if (lower.contains('podcast')) _type = 'Podcast outline';
      else if (lower.contains('lesson plan') || lower.contains('teach')) _type = 'Lesson plan';
      else if (lower.contains('image prompt') || lower.contains('picture prompt')) _type = 'Image prompt';
      else if (lower.contains('video prompt')) _type = 'Video-generation prompt';
      else if (lower.contains('code spec') || lower.contains('specification')) _type = 'Code specification';
      else _type = 'Social post';
      _topic.text = prompt
          .replaceFirst(RegExp(r'^(please\s+)?(create|write|draft|make|generate|build)\s+(me\s+)?', caseSensitive: false), '')
          .trim();
      if (_topic.text.isEmpty) _topic.text = prompt;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _generate();
      });
    }
  }

  String _buildDraft() {
    final topic = _topic.text.trim();
    final audience = _audience.text.trim().isEmpty ? 'the intended audience' : _audience.text.trim();
    final details = _details.text.trim().isEmpty ? 'Add verified facts, examples and a clear next step.' : _details.text.trim();
    switch (_type) {
      case 'Social post':
        return 'HOOK\nA compelling opening about $topic.\n\nPOST\nExplain why $topic matters to $audience. Use a $_tone voice.\n\nDETAILS\n$details\n\nCALL TO ACTION\nInvite readers to comment, share or take one clear next step.\n\nHASHTAGS\n#${topic.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')} #Learn #Ideas';
      case 'Blog article':
        return '# $topic\n\n## Introduction\nIntroduce the problem and why it matters to $audience.\n\n## Key ideas\n$details\n\n## Practical steps\n1. Define the goal.\n2. Apply the most relevant idea.\n3. Measure the result.\n\n## Conclusion\nSummarize the main insight and give the reader a next step.';
      case 'Email':
        return 'Subject: $topic\n\nHello,\n\nI am reaching out about $topic.\n\n$details\n\nPlease let me know the best next step.\n\nBest regards';
      case 'Video script':
        return 'TITLE: $topic\n\n[OPENING — 0:00]\nStart with a strong visual and hook for $audience.\n\n[MAIN SECTION]\n$details\n\n[DEMO / EXAMPLE]\nShow one concrete example.\n\n[CLOSING]\nRecap the key point and invite viewers to follow or take action.';
      case 'Product description':
        return '$topic\n\nDesigned for $audience.\n\nBENEFITS\n$details\n\nWHY IT MATTERS\nExplain the practical outcome, key differentiator and who benefits most.\n\nNEXT STEP\nAdd a truthful call to action. Confirm all specifications before publishing.';
      case 'SEO outline':
        return 'SEO CONTENT BRIEF: $topic\n\nSEARCH INTENT\nWhat is $audience trying to accomplish?\n\nPRIMARY KEYWORD\n$topic\n\nOUTLINE\n1. Clear, intent-matching title\n2. Direct answer / introduction\n3. Main sections covering: $details\n4. Useful examples and FAQs\n5. Concise conclusion\n\nAdd original evidence, descriptive headings, useful internal links and a factual meta description.';
      case 'Story':
        return 'TITLE: $topic\n\nA character wants something important, but an unexpected obstacle changes the plan. Establish the setting, raise the stakes and let the character make a difficult choice.\n\nSTORY NOTES\n$details\n\nWrite for $audience in a $_tone style. Give the ending a meaningful consequence.';
      case 'Lesson plan':
        return 'LESSON: $topic\n\nLEARNERS: $audience\n\nOBJECTIVES\n- Explain the central concept.\n- Apply it in a practical task.\n- Check understanding.\n\nMATERIAL\n$details\n\nFLOW\n1. Introduction and prior knowledge\n2. Demonstration\n3. Guided practice\n4. Independent activity\n5. Assessment and recap';
      case 'Podcast outline':
        return 'EPISODE: $topic\n\nINTRO\nWelcome listeners and frame the question.\n\nSEGMENTS\n1. Context and why it matters to $audience\n2. Main discussion: $details\n3. Example or guest questions\n4. Key takeaways\n\nOUTRO\nSummarize and invite listener feedback.';
      case 'Image prompt':
        return 'IMAGE GENERATION PROMPT\nSubject: $topic\nAudience / use: $audience\nVisual direction: $details\nStyle and mood: $_tone\nComposition: specify subject placement, camera angle, lighting, color palette, background and aspect ratio.\nQuality: coherent anatomy, clean details, no unintended text or watermark.\n\nThis is a prompt draft; image rendering requires a connected image-generation engine.';
      case 'Video-generation prompt':
        return 'VIDEO PROMPT\nConcept: $topic\nAudience: $audience\nScene and action: $details\nTone: $_tone\nSpecify shot size, camera movement, lighting, environment, subject continuity, motion, duration, frame rate and aspect ratio. Avoid abrupt scene changes unless requested.\n\nThis is a prompt draft; video rendering requires a connected video-generation engine.';
      default:
        return 'BUILD SPECIFICATION: $topic\n\nUSERS: $audience\n\nREQUIREMENTS\n$details\n\nInclude acceptance criteria, edge cases, accessibility, privacy and security requirements, tests, failure handling and a rollback plan. Do not include secrets in source code.';
    }
  }

  Future<List<Map<String, dynamic>>> _readDrafts() async {
    try {
      final raw = await _storage.read(key: _draftsKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List<dynamic>)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) { return []; }
  }

  Future<void> _saveDraft() async {
    if (_output.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Build a draft before saving.')));
      return;
    }
    final rows = await _readDrafts();
    rows.insert(0, {'title': _topic.text.trim(), 'type': _type, 'content': _output.text, 'saved_at': DateTime.now().toIso8601String()});
    final bounded = rows.take(50).toList();
    await _storage.write(key: _draftsKey, value: jsonEncode(bounded));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Draft saved securely on this device.')));
  }

  Future<void> _showSavedDrafts() async {
    final rows = await _readDrafts();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.7,
          child: rows.isEmpty
              ? const Center(child: Text('No saved drafts yet.'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) {
                    final row = rows[index];
                    return ListTile(
                      title: Text(row['title']?.toString() ?? 'Untitled'),
                      subtitle: Text(row['type']?.toString() ?? 'Draft'),
                      onTap: () {
                        setState(() {
                          _topic.text = row['title']?.toString() ?? '';
                          _type = _types.contains(row['type']) ? row['type'] as String : _types.first;
                          _output.text = row['content']?.toString() ?? '';
                        });
                        Navigator.pop(sheetContext);
                      },
                      trailing: IconButton(
                        tooltip: 'Delete draft',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          rows.removeAt(index);
                          await _storage.write(key: _draftsKey, value: jsonEncode(rows));
                          if (mounted) Navigator.pop(sheetContext);
                          if (mounted) await _showSavedDrafts();
                        },
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  void _generate() {
    if (_topic.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a topic or project first.')));
      return;
    }
    setState(() => _output.text = _buildDraft());
  }


  Future<void> _speakDraft() async {
    if (_output.text.trim().isEmpty) return;
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.48);
    await _tts.speak(_output.text);
  }

  Future<void> _stopSpeaking() async {
    await _tts.stop();
    if (mounted) setState(() => _speaking = false);
  }

  void _startStoryboardPreview() {
    if (_previewRunning) {
      _previewTimer?.cancel();
      setState(() => _previewRunning = false);
      return;
    }
    setState(() { _previewScene = 0; _previewRunning = true; });
    _previewTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      if (!mounted) { timer.cancel(); return; }
      if (_previewScene >= 3) {
        timer.cancel();
        setState(() => _previewRunning = false);
      } else {
        setState(() => _previewScene += 1);
      }
    });
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _topic.dispose();
    _audience.dispose();
    _details.dispose();
    _output.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Niko Creator Studio'), actions: [
        IconButton(tooltip: 'Saved drafts', onPressed: _showSavedDrafts, icon: const Icon(Icons.folder_open)),
        IconButton(tooltip: 'Copy draft', onPressed: _output.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: _output.text)), icon: const Icon(Icons.copy)),
        IconButton(tooltip: 'Use draft in JARVIS chat', onPressed: _output.text.isEmpty ? null : () => Navigator.of(context).pop(_output.text), icon: const Icon(Icons.send)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Create on this device', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Build scripts and storyboards offline, preview scenes, and read narration with your phone’s built-in voice. No paid media provider, API key or credit charge.', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: const [
              Text('Built-in creative tools', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text('• Script, hook and content outline builder'),
              Text('• Four-scene storyboard and visual direction'),
              Text('• On-device text-to-speech narration'),
              Text('• Private drafts stored on this device'),
              Text('• Copy content into Niko or JARVIS chat'),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(value: _type, decoration: const InputDecoration(labelText: 'Content type', border: OutlineInputBorder()), items: _types.map((type) => DropdownMenuItem(value: type, child: Text(type))).toList(), onChanged: (value) { if (value != null) setState(() => _type = value); }),
        const SizedBox(height: 12),
        TextField(controller: _topic, decoration: const InputDecoration(labelText: 'Topic / working title', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: _audience, decoration: const InputDecoration(labelText: 'Target audience (optional)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: _tone, decoration: const InputDecoration(labelText: 'Tone', border: OutlineInputBorder()), items: const ['Clear and engaging', 'Professional', 'Friendly', 'Persuasive', 'Educational', 'Creative'].map((tone) => DropdownMenuItem(value: tone, child: Text(tone))).toList(), onChanged: (value) { if (value != null) setState(() => _tone = value); }),
        const SizedBox(height: 12),
        TextField(controller: _details, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Key points, facts or requirements', alignLabelWithHint: true, border: OutlineInputBorder())),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: _generate, icon: const Icon(Icons.auto_awesome), label: const Text('Build draft')),
        if (_output.text.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text('Your draft', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: _output, minLines: 12, maxLines: null, decoration: const InputDecoration(border: OutlineInputBorder(), alignLabelWithHint: true)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, children: [
            OutlinedButton.icon(onPressed: _saveDraft, icon: const Icon(Icons.save_outlined), label: const Text('Save draft')),
            OutlinedButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: _output.text)), icon: const Icon(Icons.copy), label: const Text('Copy draft')),
            OutlinedButton.icon(onPressed: () => Navigator.of(context).pop(_output.text), icon: const Icon(Icons.send), label: const Text('Use in chat')),
          ]),
          const SizedBox(height: 20),
          const Divider(),
          const Text('Storyboard preview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 450),
            child: Card(
              key: ValueKey(_previewScene),
              color: const Color(0xFF17243A),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('SCENE ${_previewScene + 1} / 4', style: const TextStyle(color: Colors.tealAccent, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  Text(_scenes[_previewScene], style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: _startStoryboardPreview,
            icon: Icon(_previewRunning ? Icons.stop : Icons.play_arrow),
            label: Text(_previewRunning ? 'Stop preview' : 'Play storyboard preview'),
          ),
          OutlinedButton.icon(
            onPressed: _speaking ? _stopSpeaking : _speakDraft,
            icon: Icon(_speaking ? Icons.stop : Icons.record_voice_over),
            label: Text(_speaking ? 'Stop narration' : 'Read aloud on this device'),
          ),
        ],
      ]),
    );
  }
}
