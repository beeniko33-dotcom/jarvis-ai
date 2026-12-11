import 'dart:convert';\n\nimport 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class BrowserScreen extends StatefulWidget {
  const BrowserScreen({super.key});
  @override
  State<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends State<BrowserScreen> {
  final _address = TextEditingController(text: 'https://www.google.com');
  late final WebViewController _web;
  int _progress = 0;
  bool _canBack = false, _canForward = false;
  String? _error;

  @override
  void initState() {
    super.initState();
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
      ..loadRequest(Uri.parse('https://www.google.com'));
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

  Future<void> _sendPageToJarvis() async {\n    try {\n      final raw = await _web.runJavaScriptReturningResult(\n        'JSON.stringify({title: document.title, url: location.href, text: (document.body?.innerText || document.documentElement?.innerText || "").slice(0, 10000)})',\n      );\n      final decoded = raw is String ? raw : raw.toString();\n      final page = Map<String, dynamic>.from(Uri.decodeComponent(decoded).startsWith('{')\n          ? (Uri.decodeComponent(decoded).isNotEmpty ? _decodePage(Uri.decodeComponent(decoded)) : <String, dynamic>{})\n          : _decodePage(decoded));\n      if (!mounted) return;\n      Navigator.of(context).pop({\n        'title': page['title']?.toString() ?? 'Web page',\n        'url': page['url']?.toString() ?? '',\n        'text': page['text']?.toString() ?? '',\n      });\n    } catch (_) {\n      if (mounted) ScaffoldMessenger.of(context).showSnackBar(\n        const SnackBar(content: Text('Could not extract page text. Try a normal article page.')),\n      );\n    }\n  }\n\n  Map<String, dynamic> _decodePage(String value) {\n    // WebView may return a JSON string with JavaScript string escaping.\n    final normalized = value.replaceAll('\\\\u003C', '<').replaceAll('\\\\u003E', '>').replaceAll('\\\\u0026', '&');\n    return Map<String, dynamic>.from(__importJsonDecode(normalized));\n  }\n\n  dynamic __importJsonDecode(String value) {\n    // Kept in a helper so malformed page output is caught by the caller.\n    return jsonDecode(value);\n  }\n\n  Future<void> _refreshNavigation() async {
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
