import 'dart:async';

import 'package:flutter/material.dart';

import '../services/niko_ai_service.dart';

class NikoAiScreen extends StatefulWidget {
  const NikoAiScreen({super.key});

  @override
  State<NikoAiScreen> createState() => _NikoAiScreenState();
}

class _NikoMessage {
  const _NikoMessage(this.text, {required this.fromUser, this.isError = false});
  final String text;
  final bool fromUser;
  final bool isError;
}

class _NikoAiScreenState extends State<NikoAiScreen> {
  final NikoAiService _service = NikoAiService();
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_NikoMessage> _messages = [];
  bool _initializing = true;
  bool _signingIn = false;
  bool _busy = false;
  bool _signedIn = false;
  bool _freeProviderReady = false;
  bool _checkingProvider = false;
  bool _specialistPanel = false;
  String _status = 'Connect your Niko workspace to continue.';
  String _error = '';
  String _runtimeSummary = 'Runtime diagnostics have not been loaded.';
  Future<List<Map<String, dynamic>>>? _tasksFuture;
  Future<List<Map<String, dynamic>>>? _memoriesFuture;
  Future<List<Map<String, dynamic>>>? _toolsFuture;

  @override
  void initState() {
    super.initState();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      await _service.restoreSession();
      final valid = await _service.validateSession();
      if (!mounted) return;
      setState(() {
        _signedIn = valid;
        _initializing = false;
        _status = valid
            ? 'Authenticated Niko workspace · QA runtime'
            : 'Sign in with your Niko account.';
      });
      if (valid) {
        _loadWorkspaceLists();
        await _refreshProviderStatus();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _signedIn = false;
        _error = _friendly(error);
      });
    }
  }

  Future<void> _signIn() async {
    if (_signingIn) return;
    setState(() {
      _signingIn = true;
      _error = '';
      _status = 'Authenticating securely…';
    });
    try {
      await _service.signIn(_email.text, _password.text);
      if (!mounted) return;
      setState(() {
        _signedIn = true;
        _password.clear();
        _status = 'Signed in. Checking the free model provider…';
      });
      _loadWorkspaceLists();
      await _refreshProviderStatus();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _friendly(error));
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  void _loadWorkspaceLists() {
    _tasksFuture = _service.getTasks();
    _memoriesFuture = _service.getMemories();
    _toolsFuture = _service.getTools();
  }

  void _refreshWorkspaceLists() {
    setState(_loadWorkspaceLists);
  }

  Future<void> _refreshProviderStatus() async {
    if (!_signedIn || _checkingProvider) return;
    setState(() => _checkingProvider = true);
    try {
      final ready = await _service.checkFreeProvider();
      var summary = 'Runtime diagnostics unavailable.';
      try {
        final results = await Future.wait([
          _service.getRuntimeStatus(),
          _service.getTools(),
          _service.getMemories(),
        ]);
        final runtime = results[0] as Map<String, dynamic>;
        final self = runtime['self'] is Map
            ? Map<String, dynamic>.from(runtime['self'] as Map)
            : Map<String, dynamic>.from(runtime);
        final capabilities = self['capabilities'] is Map
            ? Map<String, dynamic>.from(self['capabilities'] as Map)
            : <String, dynamic>{};
        final constraints = self['constraints'] is Map
            ? Map<String, dynamic>.from(self['constraints'] as Map)
            : <String, dynamic>{};
        final tools = results[1] as List<Map<String, dynamic>>;
        final memories = results[2] as List<Map<String, dynamic>>;
        final connectedTools = tools.where((tool) => tool['connected'] == true).length;
        final chat = capabilities['streaming_chat'] == true
            ? 'provider chat permitted'
            : 'provider chat paused by QA policy';
        final memory = '${memories.length} tenant-scoped memories';
        final execution = self['external_execution_available'] == true ||
                constraints['external_execution'] == true
            ? 'external execution enabled'
            : 'external execution disabled';
        summary = '$chat · $memory · $connectedTools connected tools · $execution';
      } catch (_) {
        // Optional diagnostics must not disable a healthy Niko chat provider.
      }
      if (!mounted) return;
      setState(() {
        _freeProviderReady = ready;
        _runtimeSummary = summary;
        _status = ready
            ? 'Niko free model is available · paid inference remains disabled'
            : 'Niko account connected · no free model provider is currently available';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _freeProviderReady = false;
        _error = _friendly(error);
        _status = 'Account connected · provider status could not be verified';
      });
    } finally {
      if (mounted) setState(() => _checkingProvider = false);
    }
  }

  Future<void> _send() async {
    final message = _input.text.trim();
    if (message.isEmpty || _busy || !_signedIn) return;
    _input.clear();
    setState(() {
      _messages.add(_NikoMessage(message, fromUser: true));
      _messages.add(const _NikoMessage('Niko is working…', fromUser: false));
      _busy = true;
      _error = '';
    });
    _scrollToBottom();
    try {
      final response = await _service.sendMessage(
        message,
        specialistPanel: _specialistPanel,
      );
      if (!mounted) return;
      setState(() {
        _messages.removeLast();
        _messages.add(_NikoMessage(response, fromUser: false));
        _status = _specialistPanel && response.toLowerCase().contains('queued')
            ? 'Specialist work queued · not started'
            : 'Niko response received';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _messages.removeLast();
        final reason = _friendly(error);
        _messages.add(_NikoMessage(reason, fromUser: false, isError: true));
        _error = reason;
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _scrollToBottom();
      }
    }
  }

  Future<void> _signOut() async {
    await _service.signOut();
    if (!mounted) return;
    setState(() {
      _signedIn = false;
      _freeProviderReady = false;
      _tasksFuture = null;
      _memoriesFuture = null;
      _toolsFuture = null;
      _messages.clear();
      _status = 'Signed out of Niko AI.';
      _error = '';
    });
  }

  String _friendly(Object error) =>
      error.toString().replaceFirst('Exception: ', '').replaceFirst('FormatException: ', '');

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _service.dispose();
    _email.dispose();
    _password.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xff090e16),
      appBar: AppBar(
        backgroundColor: const Color(0xff090e16),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('NIKO AI', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2)),
            Text('CONNECTED INTELLIGENCE', style: TextStyle(fontSize: 9, color: Colors.white54, letterSpacing: 1.5)),
          ],
        ),
        actions: [
          if (_signedIn)
            IconButton(
              onPressed: _busy ? null : _refreshProviderStatus,
              icon: const Icon(Icons.sync),
              tooltip: 'Refresh provider status',
            ),
          if (_signedIn)
            IconButton(
              onPressed: _busy ? null : _signOut,
              icon: const Icon(Icons.logout),
              tooltip: 'Sign out',
            ),
        ],
      ),
      body: SafeArea(
        child: _initializing
            ? const Center(child: CircularProgressIndicator())
            : _signedIn
                ? _workspaceView()
                : _signInView(),
      ),
    );
  }

  Widget _signInView() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            color: const Color(0xff141d2a),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.hub_outlined, size: 54, color: Colors.cyanAccent),
                  const SizedBox(height: 14),
                  const Text('Sign in to Niko AI', textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  const Text(
                    'Use your existing Niko workspace account. Your password is sent directly to Supabase Auth over HTTPS and is never stored in this app.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white60, height: 1.45),
                  ),
                  const SizedBox(height: 22),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.username, AutofillHints.email],
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email_outlined)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    onSubmitted: (_) => unawaited(_signIn()),
                    style: const TextStyle(color: Colors.white),
                    decoration: const InputDecoration(labelText: 'Password', prefixIcon: Icon(Icons.lock_outline)),
                  ),
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(_error, style: const TextStyle(color: Colors.orangeAccent)),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _signingIn ? null : _signIn,
                    icon: _signingIn
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.login),
                    label: Text(_signingIn ? 'Signing in…' : 'Sign in securely'),
                  ),
                  const SizedBox(height: 12),
                  Text(_status, textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white54, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _workspaceView() {
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Material(
            color: const Color(0xff101824),
            child: const TabBar(
              isScrollable: true,
              indicatorColor: Colors.cyanAccent,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white54,
              tabs: [
                Tab(icon: Icon(Icons.chat_bubble_outline), text: 'Chat'),
                Tab(icon: Icon(Icons.task_alt), text: 'Tasks'),
                Tab(icon: Icon(Icons.psychology_outlined), text: 'Memory'),
                Tab(icon: Icon(Icons.extension_outlined), text: 'Tools'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _chatView(),
                _tasksView(),
                _memoriesView(),
                _toolsView(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
      child: Row(
        children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
          IconButton(
            onPressed: _refreshWorkspaceLists,
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh $title',
          ),
        ],
      ),
    );
  }

  Widget _loadingOrError<T>(AsyncSnapshot<T> snapshot) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Text(_friendly(snapshot.error!), textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.orangeAccent)),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _tasksView() {
    return Column(
      children: [
        _sectionHeader('Niko task queue'),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _tasksFuture,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return _loadingOrError(snapshot);
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return const Center(child: Text('No tasks recorded yet.', style: TextStyle(color: Colors.white54)));
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final status = (row['status'] ?? 'unknown').toString().toUpperCase();
                  final risk = (row['risk_class'] ?? 'R0').toString();
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    title: Text((row['title'] ?? 'Untitled task').toString(),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: Text('${row['task_type'] ?? 'general'} · $risk · ${row['created_at'] ?? ''}',
                        style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    trailing: Text(status, style: TextStyle(
                      color: status == 'SUCCEEDED' ? Colors.greenAccent : Colors.orangeAccent,
                      fontSize: 10,
                    )),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _memoriesView() {
    return Column(
      children: [
        _sectionHeader('Owner-approved memory'),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _memoriesFuture,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return _loadingOrError(snapshot);
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return const Center(child: Text('No saved memories in this workspace.', style: TextStyle(color: Colors.white54)));
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    title: Text((row['memory_type'] ?? 'memory').toString().toUpperCase(),
                        style: const TextStyle(color: Colors.cyanAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text((row['content'] ?? '').toString(),
                          maxLines: 8, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, height: 1.4)),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _toolsView() {
    return Column(
      children: [
        _sectionHeader('Connected tools'),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _toolsFuture,
            builder: (context, snapshot) {
              if (!snapshot.hasData) return _loadingOrError(snapshot);
              final rows = snapshot.data!;
              if (rows.isEmpty) {
                return const Center(child: Text('No tool catalog entries returned.', style: TextStyle(color: Colors.white54)));
              }
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                itemCount: rows.length,
                separatorBuilder: (_, __) => const Divider(color: Colors.white10),
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final connected = row['connected'] == true;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    title: Text((row['key'] ?? 'tool').toString(),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                    subtitle: Text('${row['provider'] ?? 'provider'} · ${row['risk'] ?? 'R0'} · ${row['connection_status'] ?? 'unknown'}',
                        style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    trailing: Icon(
                      connected ? Icons.check_circle : Icons.link_off,
                      color: connected ? Colors.greenAccent : Colors.white38,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _chatView() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(14, 6, 14, 10),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xff14222b),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: Colors.cyanAccent.withOpacity(.2)),
          ),
          child: Row(
            children: [
              Icon(Icons.circle, size: 9,
                  color: _freeProviderReady ? Colors.greenAccent : Colors.orangeAccent),
              const SizedBox(width: 9),
              Expanded(child: Text(
                _checkingProvider ? 'Checking Niko runtime…' : _status,
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              )),
              if (_checkingProvider) const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
        ),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: const Color(0xff111a25),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            _runtimeSummary,
            style: const TextStyle(color: Colors.white54, fontSize: 10, height: 1.4),
          ),
        ),
        SwitchListTile(
          dense: true,
          value: _specialistPanel,
          onChanged: _busy ? null : (value) => setState(() => _specialistPanel = value),
          title: const Text('Independent specialist panel', style: TextStyle(fontSize: 13)),
          subtitle: const Text('Four bounded free-tier specialist calls with a synthesis receipt.',
              style: TextStyle(color: Colors.white54, fontSize: 11)),
          activeColor: Colors.cyanAccent,
        ),
        Expanded(
          child: _messages.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome, color: Colors.cyanAccent, size: 58),
                        SizedBox(height: 16),
                        Text('Niko and JARVIS, one workspace', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold), textAlign: TextAlign.center),
                        SizedBox(height: 8),
                        Text(
                          'Niko brings its authenticated workspace, free-tier reasoning, specialist panel, research routing and memory. JARVIS keeps its on-device assistant and utilities. Consequential actions remain approval-gated.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white54, height: 1.5),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final item = _messages[index];
                    return Align(
                      alignment: item.fromUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * .88),
                        margin: const EdgeInsets.symmetric(vertical: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: item.fromUser
                              ? const Color(0xff075e68)
                              : item.isError ? const Color(0xff4a2026) : const Color(0xff1a2634),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(item.text, style: const TextStyle(color: Colors.white, height: 1.45)),
                      ),
                    );
                  },
                ),
        ),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
          decoration: const BoxDecoration(
            color: Color(0xff111923),
            border: Border(top: BorderSide(color: Colors.white10)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 5,
                  enabled: !_busy && _freeProviderReady,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_send()),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: _freeProviderReady ? 'Ask Niko AI…' : 'Niko free provider unavailable',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: const Color(0xff202a36),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _busy || !_freeProviderReady ? null : () => unawaited(_send()),
                icon: const Icon(Icons.arrow_upward_rounded),
                tooltip: 'Send to Niko',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
