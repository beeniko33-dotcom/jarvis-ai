import 'package:flutter/material.dart';
import '../services/niko_creator_engine.dart';

class NikoCreatorScreen extends StatefulWidget {
  const NikoCreatorScreen({super.key});
  @override
  State<NikoCreatorScreen> createState() => _NikoCreatorScreenState();
}

class _NikoCreatorScreenState extends State<NikoCreatorScreen> {
  final _title = TextEditingController(text: 'A new idea begins');
  final _script = TextEditingController(text: 'Welcome to Niko Creator. Turn your ideas into stories, scenes and videos.');
  bool _busy = false;
  String _status = 'On-device creator ready. No Runway, ElevenLabs or cloud media account required.';
  String? _videoPath;

  Future<void> _generate() async {
    if (_title.text.trim().isEmpty || _script.text.trim().isEmpty) {
      setState(() => _status = 'Enter a title and script first.');
      return;
    }
    setState(() { _busy = true; _status = 'Rendering your video on this iPhone…'; });
    try {
      final path = await NikoCreatorEngine.generateVideo(title: _title.text.trim(), script: _script.text.trim());
      if (!mounted) return;
      setState(() { _videoPath = path; _status = 'Video created on this device.'; });
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _readAloud() async {
    try {
      await NikoCreatorEngine.readAloud(_script.text.trim());
      if (mounted) setState(() => _status = 'Reading aloud using the iPhone system voice.');
    } catch (_) {
      if (mounted) setState(() => _status = 'System speech is unavailable on this device.');
    }
  }

  @override
  void dispose() { _title.dispose(); _script.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Niko Creator Studio')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(colors: [Color(0xff102c42), Color(0xff19243c)]),
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.auto_awesome, size: 34, color: Color(0xff6ee7f9)),
              SizedBox(height: 14),
              Text('Create privately. Render locally.', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text('Niko writes the creative brief. The on-device renderer creates a motion-title video. JARVIS keeps the workflow local and approval-first.', style: TextStyle(color: Colors.white70, height: 1.45)),
            ]),
          ),
          const SizedBox(height: 20),
          TextField(controller: _title, decoration: const InputDecoration(labelText: 'Video title', border: OutlineInputBorder())),
          const SizedBox(height: 14),
          TextField(controller: _script, minLines: 5, maxLines: 9, decoration: const InputDecoration(labelText: 'Story / narration script', alignLabelWithHint: true, border: OutlineInputBorder())),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _busy ? null : _generate, icon: const Icon(Icons.movie_creation_outlined), label: Text(_busy ? 'Rendering…' : 'Create video on this iPhone')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: _readAloud, icon: const Icon(Icons.volume_up), label: const Text('Read script aloud')),
          const SizedBox(height: 16),
          Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Creator status', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(_status),
            if (_videoPath != null) ...[
              const SizedBox(height: 10),
              const Text('Saved video file'),
              SelectableText(_videoPath!, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 10),
              OutlinedButton.icon(onPressed: () => NikoCreatorEngine.shareVideo(_videoPath!), icon: const Icon(Icons.ios_share), label: const Text('Export / share video')),
            ],
          ]))),
          const SizedBox(height: 12),
          const Text('This first local renderer creates a 720p animated title-card MP4. Photorealistic text-to-video, arbitrary generated scenes and exported narration audio are not yet implemented.', style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4)),
        ],
      ),
    );
  }
}
