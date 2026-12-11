import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class OptimizerScreen extends StatefulWidget {
  final bool applyMemorySaverOnOpen;
  const OptimizerScreen({super.key, this.applyMemorySaverOnOpen = false});
  @override
  State<OptimizerScreen> createState() => _OptimizerScreenState();
}

class _OptimizerScreenState extends State<OptimizerScreen> {
  int _samples = 0, _janky = 0;
  double _averageMs = 0, _worstMs = 0;
  final List<double> _recent = [];
  late final int _defaultCacheItems;
  late final int _defaultCacheBytes;
  bool _memorySaver = false;

  @override
  void initState() {
    super.initState();
    final cache = PaintingBinding.instance.imageCache;
    _defaultCacheItems = cache.maximumSize;
    _defaultCacheBytes = cache.maximumSizeBytes;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    if (widget.applyMemorySaverOnOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_memorySaver) _applyMemorySaver();
      });
    }
  }
  void _onTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      final ms = timing.totalSpan.inMicroseconds / 1000;
      _recent.add(ms);
      if (_recent.length > 120) _recent.removeAt(0);
      if (ms > 16.7) _janky++;
      _samples++;
      if (ms > _worstMs) _worstMs = ms;
    }
    if (_recent.isNotEmpty && mounted && _samples % 15 == 0) {
      setState(() => _averageMs = _recent.reduce((a, b) => a + b) / _recent.length);
    }
  }

  void _applyMemorySaver() {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = 80;
    cache.maximumSizeBytes = 32 * 1024 * 1024;
    setState(() => _memorySaver = true);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Memory-saver profile applied: image cache capped at 32 MB / 80 images.')));
  }

  void _restoreCacheProfile() {
    final cache = PaintingBinding.instance.imageCache;
    cache.maximumSize = _defaultCacheItems;
    cache.maximumSizeBytes = _defaultCacheBytes;
    setState(() => _memorySaver = false);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Original image-cache limits restored.')));
  }

  void _clearImageCache() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Decoded image cache cleared. Images may reload when revisited.')));
  }

  @override
  void dispose() { SchedulerBinding.instance.removeTimingsCallback(_onTimings); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final cache = PaintingBinding.instance.imageCache;
    final fps = _averageMs <= 0 ? 0 : (1000 / _averageMs).round();
    return Scaffold(
      appBar: AppBar(title: const Text('JARVIS Optimizer')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Live performance monitor', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        const Text('Measures rendered frame timing while this screen is open. It does not overclock the phone or change Android system settings.', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.55,
          children: [
            _metric('Estimated FPS', fps == 0 ? '—' : '$fps', 'Based on recent frames'),
            _metric('Average frame', '${_averageMs.toStringAsFixed(1)} ms', 'Recent sample window'),
            _metric('Slow frames', '$_janky', 'Over 16.7 ms'),
            _metric('Frames sampled', '$_samples', 'Since opening this page'),
          ],
        ),
        const SizedBox(height: 14),
        _metric('Decoded image cache', '${cache.currentSize} images', '${(cache.currentSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB currently cached'),
        const SizedBox(height: 12),
        _metric('Largest frame time', '${_worstMs.toStringAsFixed(1)} ms', 'Observed during this session'),
        const SizedBox(height: 18),
        FilledButton.icon(onPressed: _memorySaver ? null : _applyMemorySaver, icon: const Icon(Icons.memory), label: const Text('Apply memory-saver profile')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _memorySaver ? _restoreCacheProfile : null, icon: const Icon(Icons.restart_alt), label: const Text('Restore original cache limits')),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _clearImageCache, icon: const Icon(Icons.cleaning_services), label: const Text('Clear decoded image cache')),
        const SizedBox(height: 12),
        const Text('Built-in efficiency measures', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        const SizedBox(height: 8),
        const ListTile(leading: Icon(Icons.history), title: Text('Bounded chat history'), subtitle: Text('The standalone API keeps local history bounded to avoid unbounded growth.')),
        const ListTile(leading: Icon(Icons.timer_outlined), title: Text('Request timeouts'), subtitle: Text('Backend requests use short timeouts and fall back locally if the service is unavailable.')),
        const ListTile(leading: Icon(Icons.memory), title: Text('On-demand media'), subtitle: Text('Browser pages and generated drafts load only when opened.')),
        const ListTile(leading: Icon(Icons.shield_outlined), title: Text('Safe optimization'), subtitle: Text('No background task killer, battery bypass, hidden data deletion or automatic network activity.')),
        const SizedBox(height: 8),
        Text('Tip: close heavy browser tabs and other apps if the phone is low on memory. Cache clearing can temporarily make images slower to reload.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      ]),
    );
  }

  Widget _metric(String title, String value, String subtitle) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
      Text(title, style: const TextStyle(color: Colors.white60, fontSize: 12)),
      const SizedBox(height: 5),
      Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
      Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 11), maxLines: 2, overflow: TextOverflow.ellipsis),
    ])),
  );
}
