// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/universal_html.dart' as web;

/// LJ fork, web version: a network's own sign-in page, running in a browser
/// on the LegacyChat server and shown here (server-addon/signin.go). The
/// server reads the cookies the bridge asked for and this page closes by
/// itself, returning them like [CookieLoginPage] does in the apps.
class RemoteSignInPage extends StatefulWidget {
  final Client client;
  final String title;
  final Map<String, dynamic> params;
  const RemoteSignInPage({
    required this.client,
    required this.title,
    required this.params,
    super.key,
  });

  @override
  State<RemoteSignInPage> createState() => _RemoteSignInPageState();
}

class _RemoteSignInPageState extends State<RemoteSignInPage> {
  String? _session;
  String? _viewer;
  String? _error;
  Timer? _poll;
  bool _done = false;
  final _typed = TextEditingController();
  bool _hideTyped = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final json = await BridgeApi.addon(
        widget.client,
        'POST',
        '/_lj/signin/start',
        widget.params,
      );
      if (!mounted) return;
      setState(() {
        _session = json['session'] as String;
        _viewer = widget.client.homeserver!
            .resolve(json['viewer'] as String)
            .toString();
      });
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _check());
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _check() async {
    final session = _session;
    if (session == null || _done) return;
    try {
      final json = await BridgeApi.addon(
        widget.client,
        'GET',
        '/_lj/signin/$session/result',
      );
      if (!mounted || _done) return;
      switch (json['status']) {
        case 'done':
          _done = true;
          _poll?.cancel();
          Navigator.of(
            context,
          ).pop((json['values'] as Map).map((k, v) => MapEntry('$k', '$v')));
        case 'gone':
          _poll?.cancel();
          setState(
            () => _error =
                'The sign-in window closed (it lasts 15 minutes, and only '
                'one person can sign in at a time). Go back and try again.',
          );
      }
    } catch (_) {
      // a hiccup: ask again on the next tick
    }
  }

  /// Types into the sign-in page's focused field (phones can't open a
  /// keyboard inside the streamed view).
  Future<void> _input({String? text, String? key}) async {
    final session = _session;
    if (session == null) return;
    try {
      await BridgeApi.addon(
        widget.client,
        'POST',
        '/_lj/signin/$session/input',
        {'text': ?text, 'key': ?key},
      );
      if (text != null) _typed.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  void dispose() {
    _typed.dispose();
    _poll?.cancel();
    final session = _session;
    if (session != null && !_done) {
      unawaited(
        BridgeApi.addon(
          widget.client,
          'POST',
          '/_lj/signin/$session/cancel',
        ).catchError((_) => <String, dynamic>{}),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewer = _viewer;
    return Scaffold(
      appBar: AppBar(title: Text('Sign in to ${widget.title}')),
      body: _error != null
          ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!))
          : viewer == null
          ? const Center(child: CircularProgressIndicator.adaptive())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    'Sign in to ${widget.title} below. This window runs on '
                    'your LegacyChat server and closes by itself when you\'re '
                    'signed in.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _typed,
                        obscureText: _hideTyped,
                        autocorrect: false,
                        enableSuggestions: false,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (v) => _input(text: v),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText:
                              'Type here, then Send (goes into the box '
                              'that\'s selected below)',
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: _hideTyped
                                    ? 'Show'
                                    : 'Hide (passwords)',
                                icon: Icon(
                                  _hideTyped
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () =>
                                    setState(() => _hideTyped = !_hideTyped),
                              ),
                              IconButton(
                                tooltip: 'Send',
                                icon: const Icon(Icons.send_outlined),
                                onPressed: () => _input(text: _typed.text),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (key, label) in const [
                            ('Tab', 'Next box (Tab)'),
                            ('Enter', 'Enter'),
                            ('Backspace', 'Delete ⌫'),
                            ('Escape', 'Close popup (Esc)'),
                          ])
                            ActionChip(
                              label: Text(label),
                              onPressed: () => _input(key: key),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: HtmlElementView.fromTagName(
                    tagName: 'iframe',
                    onElementCreated: (Object e) {
                      final frame = e as web.IFrameElement;
                      frame.src = viewer;
                      frame.allow = 'clipboard-read; clipboard-write; autoplay';
                      frame.style
                        ..border = '0'
                        ..width = '100%'
                        ..height = '100%';
                    },
                  ),
                ),
              ],
            ),
    );
  }
}
