import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:audioplayers/audioplayers.dart';
import '../services/api_service.dart';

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
  final _voiceId = TextEditingController();
  final _api = ApiService();
  final _audioPlayer = AudioPlayer();
  static const _storage = FlutterSecureStorage();
  static const _draftsKey = 'jarvis_content_drafts_v1';
  String _type = _types.first;
  String _tone = 'Clear and engaging';
  int _videoDuration = 5;
  String _videoRatio = '16:9';
  bool _mediaBusy = false;
  Map<String, dynamic> _providers = {};
  List<Map<String, dynamic>> _mediaJobs = [];
  String? _videoJobId;
  String? _videoStatus;
  String? _videoUrl;
  String? _mediaError;

  @override
  void initState() {
    super.initState();
    _refreshMediaStatus();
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


  Future<void> _refreshMediaStatus() async {
    try {
      final providers = await _api.getJson('/creative/media/providers');
      final jobsResponse = await _api.getJson('/creative/media/jobs');
      if (!mounted) return;
      setState(() {
        _providers = providers;
        _mediaJobs = (jobsResponse['jobs'] as List<dynamic>? ?? [])
            .whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
        _mediaError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _mediaError = error.toString());
    }
  }

  Future<bool> _confirmMediaCost(String title, String message) async {
    return await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Confirm')),
        ],
      ),
    ) ?? false;
  }

  Future<void> _generateRunwayVideo() async {
    if (_output.text.trim().length < 8) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create or enter a video prompt first.')));
      return;
    }
    final runway = _providers['runway'] as Map<String, dynamic>? ?? {};
    if (runway['configured'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Runway is not configured on the JARVIS backend yet.')));
      return;
    }
    final credits = _videoDuration * 9;
    final usd = (credits * 0.01).toStringAsFixed(2);
    setState(() { _mediaBusy = true; _mediaError = null; _videoUrl = null; _videoStatus = 'Preparing approval…'; });
    String? jobId;
    try {
      final brief = await _api.postJson('/creative/video-jobs', {
        'prompt': _output.text.trim().substring(0, _output.text.trim().length > 2500 ? 2500 : _output.text.trim().length),
        'requested_by': 'owner',
        'mode': 'text_to_video',
        'duration_seconds': _videoDuration,
        'aspect_ratio': _videoRatio,
      });
      jobId = brief['job_id']?.toString();
      if (jobId == null || jobId.isEmpty) throw Exception('The backend did not return a video job ID.');
      final accepted = await _confirmMediaCost(
        'Confirm Runway video generation',
        'Generate a $_videoDuration-second 720p Kling 3.0 Standard video without generated audio?\n\nEstimated charge: $credits credits (about $usd before tax). This is a paid provider request.',
      );
      if (!accepted) {
        await _api.postJson('/creative/video-jobs/$jobId/cancel', {});
        if (mounted) setState(() => _videoStatus = 'Cancelled before submission.');
        return;
      }
      await _api.postJson('/creative/video-jobs/$jobId/approve', {});
      final submitted = await _api.postJson('/creative/video-jobs/$jobId/render', {'confirmed_credits': credits});
      if (!mounted) return;
      setState(() {
        _videoJobId = jobId;
        _videoStatus = submitted['status']?.toString() ?? 'rendering';
      });
      await _refreshMediaStatus();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Runway accepted the video job. Check its status to retrieve the result.')));
    } catch (error) {
      if (!mounted) return;
      setState(() { _mediaError = error.toString(); _videoStatus = 'Not submitted'; });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video generation: $error')));
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _checkRunwayVideo() async {
    final jobId = _videoJobId;
    if (jobId == null) return;
    setState(() => _mediaBusy = true);
    try {
      final result = await _api.getJson('/creative/video-jobs/$jobId/render');
      if (!mounted) return;
      setState(() {
        _videoStatus = result['status']?.toString();
        _videoUrl = result['video_url']?.toString();
      });
      if (_videoUrl != null && _videoUrl!.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Video ready. Save it promptly; provider links are temporary.')));
      }
    } catch (error) {
      if (mounted) setState(() => _mediaError = error.toString());
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  Future<void> _generateElevenLabsVoiceover() async {
    final text = _output.text.trim();
    final voiceId = _voiceId.text.trim();
    if (text.isEmpty || voiceId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter narration text and an ElevenLabs voice ID.')));
      return;
    }
    final eleven = _providers['elevenlabs'] as Map<String, dynamic>? ?? {};
    if (eleven['configured'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ElevenLabs is not configured on the JARVIS backend yet.')));
      return;
    }
    final accepted = await _confirmMediaCost(
      'Confirm ElevenLabs voiceover',
      'Generate an MP3 voiceover from ${text.length} characters using your selected voice. This consumes your ElevenLabs account quota or credits. Continue?',
    );
    if (!accepted) return;
    setState(() => _mediaBusy = true);
    try {
      final result = await _api.postJson('/creative/media/voiceover', {
        'text': text.substring(0, text.length > 3000 ? 3000 : text.length),
        'voice_id': voiceId,
        'confirmed': true,
      });
      final encoded = result['audio_base64']?.toString() ?? '';
      if (encoded.isEmpty) throw Exception('ElevenLabs returned no audio data.');
      final bytes = base64Decode(encoded);
      await _audioPlayer.play(BytesSource(bytes, mimeType: 'audio/mpeg'));
      await _refreshMediaStatus();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('ElevenLabs voiceover generated and playing.')));
    } catch (error) {
      if (mounted) {
        setState(() => _mediaError = error.toString());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Voiceover generation: $error')));
      }
    } finally {
      if (mounted) setState(() => _mediaBusy = false);
    }
  }

  @override
  void dispose() { _topic.dispose(); _audience.dispose(); _details.dispose(); _output.dispose(); _voiceId.dispose(); _audioPlayer.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Niko Studio'), actions: [
        IconButton(tooltip: 'Saved drafts', onPressed: _showSavedDrafts, icon: const Icon(Icons.folder_open)),
        IconButton(tooltip: 'Copy draft', onPressed: _output.text.isEmpty ? null : () => Clipboard.setData(ClipboardData(text: _output.text)), icon: const Icon(Icons.copy)),
        IconButton(tooltip: 'Use draft in JARVIS chat', onPressed: _output.text.isEmpty ? null : () => Navigator.of(context).pop(_output.text), icon: const Icon(Icons.send)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Niko Studio · Creative production', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Draft scripts offline, then use the connected JARVIS backend for approved Runway video rendering and ElevenLabs voiceovers. Provider keys remain server-side.', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 18),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Provider connection', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Runway video: ${(_providers['runway'] as Map<String, dynamic>?)?['configured'] == true ? 'Connected' : 'Not configured'}'),
              Text('ElevenLabs voice: ${(_providers['elevenlabs'] as Map<String, dynamic>?)?['configured'] == true ? 'Connected' : 'Not configured'}'),
              if (_mediaError != null) Text(_mediaError!, style: const TextStyle(color: Colors.orangeAccent)),
              Align(alignment: Alignment.centerRight, child: TextButton.icon(
                onPressed: _mediaBusy ? null : _refreshMediaStatus,
                icon: const Icon(Icons.refresh), label: const Text('Refresh status'),
              )),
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
          const Text('Video production · Runway', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _videoDuration,
            decoration: const InputDecoration(labelText: 'Video length', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 5, child: Text('5 seconds · 45 credits · about \$0.45')),
              DropdownMenuItem(value: 10, child: Text('10 seconds · 90 credits · about \$0.90')),
            ],
            onChanged: _mediaBusy ? null : (value) { if (value != null) setState(() => _videoDuration = value); },
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _videoRatio,
            decoration: const InputDecoration(labelText: 'Video aspect ratio', border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: '16:9', child: Text('Landscape 16:9')),
              DropdownMenuItem(value: '9:16', child: Text('Portrait 9:16')),
              DropdownMenuItem(value: '1:1', child: Text('Square 1:1')),
            ],
            onChanged: _mediaBusy ? null : (value) { if (value != null) setState(() => _videoRatio = value); },
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _mediaBusy ? null : _generateRunwayVideo,
            icon: const Icon(Icons.movie_creation_outlined),
            label: Text(_mediaBusy ? 'Working…' : 'Generate video (paid)'),
          ),
          if (_videoJobId != null) ...[
            Text('Video job: $_videoStatus'),
            OutlinedButton.icon(onPressed: _mediaBusy ? null : _checkRunwayVideo, icon: const Icon(Icons.refresh), label: const Text('Check video status')),
          ],
          if (_videoUrl != null) SelectableText('Video result: $_videoUrl'),
          const SizedBox(height: 20),
          const Divider(),
          const Text('Voiceover production · ElevenLabs', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(controller: _voiceId, decoration: const InputDecoration(labelText: 'ElevenLabs voice ID', hintText: 'Paste a voice ID from your account', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _mediaBusy ? null : _generateElevenLabsVoiceover,
            icon: const Icon(Icons.record_voice_over),
            label: const Text('Generate and play voiceover'),
          ),
          OutlinedButton.icon(onPressed: _audioPlayer.state == PlayerState.playing ? () => _audioPlayer.pause() : () => _audioPlayer.resume(), icon: const Icon(Icons.pause), label: const Text('Pause / resume audio')),
          if (_mediaJobs.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Recent voiceover jobs', style: TextStyle(fontWeight: FontWeight.bold)),
            ..._mediaJobs.take(5).map((job) => ListTile(
              dense: true,
              leading: const Icon(Icons.audio_file),
              title: Text(job['kind']?.toString() ?? 'Media job'),
              subtitle: Text('${job['status']} · ${job['created_at']}'),
            )),
          ],
        ],
      ]),
    );
  }
}
