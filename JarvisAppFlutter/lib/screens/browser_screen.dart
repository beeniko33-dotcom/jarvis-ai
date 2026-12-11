import 'dart:convert';\n\nimport 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class BrowserScreen extends StatefulWidget {
  final String? initialAddress;
  const BrowserScreen({super.key, this.initialAddress});
  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _address = TextEditingController();
  late final WebViewController _web;
  int _progress = 0;
  bool _canBack = false, _canForward = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAddress?.trim().isNotEmpty == true
        ? widget.initialAddress!.trim()
        : 'https://www.google.com';
    _address.text = initial;
    final initialUri = initial.contains(RegExp(r'\\s'))
        ? Uri.https('www.google.com', '/search', {'q': initial})
        : Uri.tryParse(initial.startsWith('http://') || initial.startsWith('https://') ? initial : 'https://$initial') ?? Uri.parse('https://www.google.com');
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onProgress: (value) { if (mounted) setState(() => _progress = value); },
        onPageStarted: (_) { if (mounted) setState(() => _error = null); },
        onPageFinished: (url) async {
          if (!mounted) return;
          _address.text = url;
          await _refreshNavigation();
          if (mounted) setState(() => _progress = 100);
        },
        onWebResourceError: (error) {
          if (error.isForMainFrame == true && mounted) {
            setState(() => _error = 'Page could not load: ${error.description}');
          }
        },
        onNavigationRequest: (request) {
          final uri = Uri.tryParse(request.url);
          if (uri == null || !const ['http', 'https'].contains(uri.scheme)) {
            return NavigationDecision.prevent;
          }
          return NavigationDecision.navigate;
        },
      ))
      ..loadRequest(initialUri);
  }

  Future<void> _navigate() async {
    final raw = _address.text.trim();
    if (raw.isEmpty) return;
    Uri? uri;
    if (raw.contains(RegExp(r'\s')) || (!raw.contains('.') && !raw.contains('/'))) {
      uri = Uri.https('www.google.com', '/search', {'q': raw});
    } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
      uri = Uri.tryParse(raw);
    } else {
      uri = Uri.tryParse('https://$raw');
    }
    if (uri == null || !const ['http', 'https'].contains(uri.scheme)) {
      setState(() => _error = 'Only HTTP and HTTPS websites are supported.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() { _error = null; _progress = 1; });
    await _web.loadRequest(uri);
  }

  Future<void> _sendPageToJarvis() async {
    try {
      final raw = await _web.runJavaScriptReturningResult(
        'JSON.stringify({title: document.title, url: location.href, text: (document.body?.innerText || document.documentElement?.innerText || "").slice(0, 10000)})',
      );
      final decoded = raw is String ? raw : raw.toString();
      final page = Map<String, dynamic>.from(jsonDecode(decoded) as Map);
      if (!mounted) return;
      Navigator.of(context).pop({
        'title': page['title']?.toString() ?? 'Web page',
        'url': page['url']?.toString() ?? '',
        'text': page['text']?.toString() ?? '',
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not extract page text. Try a normal article page.')),
        );
      }
    }
  }

  Future<void> _refreshNavigation() async {
    final back = await _web.canGoBack();
    final forward = await _web.canGoForward();
    if (mounted) setState(() { _canBack = back; _canForward = forward; });
  }

  @override
  void dispose() { _address.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('JARVIS Browser'), actions: [
        IconButton(tooltip: 'Send page to JARVIS', onPressed: _sendPageToJarvis, icon: const Icon(Icons.auto_awesome)),
        IconButton(tooltip: 'Reload', onPressed: () => _web.reload(), icon: const Icon(Icons.refresh)),
      ]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: TextField(
            controller: _address,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _navigate(),
            decoration: InputDecoration(
              hintText: 'Search or enter website',
              prefixIcon: const Icon(Icons.public),
              suffixIcon: IconButton(onPressed: _navigate, icon: const Icon(Icons.arrow_forward)),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ),
        if (_progress < 100) LinearProgressIndicator(value: _progress == 0 ? null : _progress / 100, minHeight: 2),
        if (_error != null) MaterialBanner(
          content: Text(_error!),
          actions: [TextButton(onPressed: _navigate, child: const Text('Retry'))],
        ),
        Expanded(child: WebViewWidget(controller: _web)),
        SafeArea(top: false, child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          IconButton(onPressed: _canBack ? () async { await _web.goBack(); await _refreshNavigation(); } : null, icon: const Icon(Icons.arrow_back)),
          IconButton(onPressed: _canForward ? () async { await _web.goForward(); await _refreshNavigation(); } : null, icon: const Icon(Icons.arrow_forward)),
          IconButton(onPressed: () => _web.loadRequest(Uri.parse('https://www.google.com')), icon: const Icon(Icons.home_outlined)),
          IconButton(onPressed: () => _web.reload(), icon: const Icon(Icons.refresh)),
        ])),
      ]),
    );
  }
}
