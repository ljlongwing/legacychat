// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: a bridge "cookies" login step done for the user: the network's
/// sign-in page opens here, and once the bridge's cookies exist they are read
/// and handed back (no devtools copying). Pops with {fieldId: value}.
class CookieLoginPage extends StatefulWidget {
  final String title;
  final Map<String, dynamic> params;
  const CookieLoginPage({required this.title, required this.params, super.key});

  /// Built-in browser with cookie access: Android and Windows (not web/Linux).
  static bool get supported =>
      !kIsWeb && (PlatformInfos.isAndroid || PlatformInfos.isWindows);

  /// Whether every required field can be read here: cookies, local storage,
  /// or "special" values the bridge's own extract_js script hands back.
  static bool canAutomate(Map<String, dynamic> params) {
    final hasJs = (params['extract_js'] as String? ?? '').isNotEmpty;
    return (params['fields'] as List).every(
      (f) =>
          f['required'] != true ||
          (f['sources'] as List).any(
            (s) =>
                s['type'] == 'cookie' ||
                s['type'] == 'local_storage' ||
                (hasJs && s['type'] == 'special'),
          ),
    );
  }

  @override
  State<CookieLoginPage> createState() => _CookieLoginPageState();
}

class _CookieLoginPageState extends State<CookieLoginPage> {
  InAppWebViewController? _web;
  Timer? _poll;
  bool _done = false;

  /// Values extract_js resolved with, by field id.
  final _special = <String, String>{};
  late final Future<String?> _userAgent = _pickUserAgent();

  Future<String?> _pickUserAgent() async {
    // A fresh sign-in: old cookies would be sent straight back (and may be dead).
    await CookieManager.instance().deleteAllCookies();
    // The bridge's own session (e.g. Google Messages' security check runs as
    // the account it just signed in with).
    for (final c in (widget.params['initial_cookies'] as List? ?? const [])) {
      final domain = (c['domain'] as String? ?? '').replaceFirst(
        RegExp(r'^\.'),
        '',
      );
      await CookieManager.instance().setCookie(
        url: WebUri('https://$domain${c['path'] ?? '/'}'),
        name: c['name'] as String,
        value: c['value'] as String,
        domain: c['domain'] as String?,
        path: c['path'] as String? ?? '/',
        isSecure: c['secure'] == true,
        isHttpOnly: c['http_only'] == true,
      );
    }
    final given = widget.params['user_agent'] as String?;
    if (given != null && given.isNotEmpty) return given;
    // The Google Voice bridge talks to Google as Linux Chrome; sign in as the
    // same browser so the session doesn't look like it moved devices (12-15:
    // a session signed in from the app died after ~2 h; the old one made in
    // Linux Chrome lasted a week). shortcut: matches libgv.UserAgent
    // (Chrome 157); update if the bridge bumps it.
    final host = Uri.tryParse(widget.params['url'] as String? ?? '')?.host;
    if (host == 'voice.google.com') {
      return 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/157.0.0.0 Safari/537.36';
    }
    final hints = (widget.params['user_agent_hints'] as List? ?? const []);
    if (hints.contains('native') || !PlatformInfos.isAndroid) return null;
    // Google refuses sign-in inside apps it recognises as an Android WebView.
    var ua = (await InAppWebViewController.getDefaultUserAgent())
        .replaceAll('; wv', '')
        .replaceAll(RegExp(r'Version/\S+ '), '');
    if (hints.contains('desktop')) {
      // e.g. Slack sends phones to its app store page instead of signing in.
      ua = ua
          .replaceFirst(
            RegExp(r'\(Linux; Android[^)]*\)'),
            '(Windows NT 10.0; Win64; x64)',
          )
          .replaceAll(' Mobile', '');
    }
    return ua;
  }

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _tryCollect());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _tryCollect() async {
    final web = _web;
    if (web == null || _done) return;
    final pattern = widget.params['wait_for_url_pattern'] as String?;
    if (pattern != null && pattern.isNotEmpty) {
      final url = (await web.getUrl())?.toString() ?? '';
      if (!RegExp(pattern).hasMatch(url)) return;
    }
    final values = await _collect(web);
    if (values == null || _done || !mounted) return;
    _done = true;
    Navigator.of(context).pop(values);
  }

  Future<Map<String, String>?> _collect(InAppWebViewController web) async {
    final out = <String, String>{};
    for (final field in widget.params['fields'] as List) {
      final pattern = field['pattern'] as String?;
      for (final src in field['sources'] as List) {
        String? v;
        try {
          if (src['type'] == 'cookie') {
            final domain = (src['cookie_domain'] as String? ?? '').replaceFirst(
              RegExp(r'^\.'),
              '',
            );
            final url = domain.isEmpty
                ? await web.getUrl()
                : WebUri('https://$domain/');
            if (url == null) continue;
            final cookies = await CookieManager.instance().getCookies(
              url: url,
              webViewController: web,
            );
            v = cookies
                .firstWhereOrNull((c) => c.name == src['name'])
                ?.value
                ?.toString();
          } else if (src['type'] == 'special') {
            v = _special[field['id']];
          } else if (src['type'] == 'local_storage') {
            v = (await web.evaluateJavascript(
              source: 'localStorage.getItem(${jsonEncode(src['name'])})',
            ))?.toString();
          }
        } catch (_) {}
        if (v == null || v.isEmpty || v == 'null') continue;
        if (pattern != null && !RegExp(pattern).hasMatch(v)) continue;
        out[field['id'] as String] = v;
        break;
      }
      if (field['required'] == true && !out.containsKey(field['id'])) {
        return null;
      }
    }
    return out;
  }

  /// The bridge's extract_js: once per page, resolves with values (e.g. a
  /// CAPTCHA answer or Slack's token) that cookies alone don't give.
  Future<void> _runExtract(InAppWebViewController web) async {
    final js = widget.params['extract_js'] as String? ?? '';
    if (js.isEmpty) return;
    try {
      final result = await web.callAsyncJavaScript(
        functionBody: 'return await ($js);',
      );
      final value = result?.value;
      if (value is Map) {
        for (final e in value.entries) {
          if (e.value != null) _special['${e.key}'] = '${e.value}';
        }
      }
    } catch (_) {}
    await _tryCollect();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: FutureBuilder<String?>(
      future: _userAgent,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        return InAppWebView(
          initialUrlRequest: URLRequest(
            url: WebUri(widget.params['url'] as String),
          ),
          initialSettings: InAppWebViewSettings(
            userAgent: snap.data,
            requestedWithHeaderOriginAllowList: {},
            thirdPartyCookiesEnabled: true,
          ),
          initialUserScripts: UnmodifiableListView([
            if ((widget.params['init_js'] as String? ?? '').isNotEmpty)
              UserScript(
                source: widget.params['init_js'] as String,
                injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                forMainFrameOnly: true,
              ),
          ]),
          onWebViewCreated: (c) => _web = c,
          onLoadStop: (c, _) {
            _tryCollect();
            _runExtract(c);
          },
        );
      },
    ),
  );
}
