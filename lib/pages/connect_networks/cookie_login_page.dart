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

  /// Whether every required field can be read from cookies or local storage.
  static bool canAutomate(Map<String, dynamic> params) =>
      (params['fields'] as List).every(
        (f) =>
            f['required'] != true ||
            (f['sources'] as List).any(
              (s) => s['type'] == 'cookie' || s['type'] == 'local_storage',
            ),
      );

  @override
  State<CookieLoginPage> createState() => _CookieLoginPageState();
}

class _CookieLoginPageState extends State<CookieLoginPage> {
  InAppWebViewController? _web;
  Timer? _poll;
  bool _done = false;
  late final Future<String?> _userAgent = _pickUserAgent();

  Future<String?> _pickUserAgent() async {
    // A fresh sign-in: old cookies would be sent straight back (and may be dead).
    await CookieManager.instance().deleteAllCookies();
    final given = widget.params['user_agent'] as String?;
    if (given != null && given.isNotEmpty) return given;
    if (!PlatformInfos.isAndroid) return null;
    // Google refuses sign-in inside apps it recognises as an Android WebView.
    final ua = await InAppWebViewController.getDefaultUserAgent();
    return ua.replaceAll('; wv', '').replaceAll(RegExp(r'Version/\S+ '), '');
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
          onWebViewCreated: (c) => _web = c,
          onLoadStop: (_, _) => _tryCollect(),
        );
      },
    ),
  );
}
