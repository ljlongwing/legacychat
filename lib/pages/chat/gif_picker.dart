// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: GIF search powered by KLIPY. A key set in Settings goes direct;
/// otherwise the homeserver's /_lj/gifs proxy (matrix-search on LJ's server)
/// holds the key, so no build carries one.

class KlipyGif {
  final String title;
  final String previewUrl;
  final String sendUrl;
  final int width;
  final int height;

  const KlipyGif(
    this.title,
    this.previewUrl,
    this.sendUrl,
    this.width,
    this.height,
  );

  static KlipyGif? fromJson(Map<String, dynamic> json) {
    try {
      return _fromJson(json);
    } catch (_) {
      return null; // one odd item shouldn't hide the whole result list
    }
  }

  static KlipyGif? _fromJson(Map<String, dynamic> json) {
    if (json['type'] != null && json['type'] != 'gif') return null; // ads
    final file = json['file'] as Map<String, dynamic>?;
    final preview = file?['sm']?['webp'] ?? file?['sm']?['gif'];
    final send = file?['md']?['gif'] ?? file?['hd']?['gif'];
    if (preview == null || send == null) return null;
    return KlipyGif(
      json['title'] as String? ?? 'GIF',
      preview['url'] as String,
      send['url'] as String,
      send['width'] as int? ?? 0,
      send['height'] as int? ?? 0,
    );
  }
}

Future<List<KlipyGif>> searchKlipy(String query) async {
  final path = query.trim().isEmpty ? 'trending' : 'search';
  final params = {'per_page': '48', if (path == 'search') 'q': query.trim()};
  final own = GifPicker.ownKey;
  final proxy = GifPicker._proxyClient;
  final resp = own.isNotEmpty || proxy == null
      ? await http.get(
          Uri.https('api.klipy.com', '/api/v1/$own/gifs/$path', params),
        )
      : await proxy.httpClient.get(
          proxy.homeserver!
              .resolve('/_lj/gifs/$path')
              .replace(queryParameters: params),
          headers: {'Authorization': 'Bearer ${proxy.accessToken}'},
        );
  if (resp.statusCode != 200) throw Exception('KLIPY ${resp.statusCode}');
  final items = (jsonDecode(resp.body)['data']['data'] as List)
      .cast<Map<String, dynamic>>();
  return items.map(KlipyGif.fromJson).whereType<KlipyGif>().toList();
}

class GifPicker extends StatefulWidget {
  final void Function(KlipyGif gif) onSelected;
  const GifPicker({required this.onSelected, super.key});

  static String get ownKey => AppSettings.klipyApiKey.value.trim();

  /// Set once the homeserver answered on /_lj/gifs (see [probeProxy]).
  static Client? _proxyClient;
  static bool _probed = false;

  static bool get hasProxy => _proxyClient != null;

  static bool get available => ownKey.isNotEmpty || hasProxy;

  /// Once per app run: does this homeserver offer the GIF proxy?
  static Future<void> probeProxy(Client client) async {
    if (_probed || client.homeserver == null) return;
    _probed = true;
    try {
      final resp = await client.httpClient
          .get(
            client.homeserver!.resolve('/_lj/gifs/trending?per_page=1'),
            headers: {'Authorization': 'Bearer ${client.accessToken}'},
          )
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode == 200) _proxyClient = client;
    } catch (e) {
      _probed = false; // offline at start-up: try again on a later sync
    }
  }

  @override
  State<GifPicker> createState() => _GifPickerState();
}

class _GifPickerState extends State<GifPicker> {
  // shortcut: first 48 results only, no infinite scroll; add paging if wanted.
  Future<List<KlipyGif>> _results = searchKlipy('');
  Timer? _debounce;

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => setState(() => _results = searchKlipy(q)),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.onInverseSurface,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TextField(
              decoration: InputDecoration(
                filled: true,
                fillColor: theme.colorScheme.secondaryContainer,
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(99),
                ),
                contentPadding: EdgeInsets.zero,
                hintText: 'Search KLIPY',
                prefixIcon: const Icon(Icons.search_outlined),
              ),
              onChanged: _onChanged,
            ),
          ),
          Expanded(
            child: FutureBuilder<List<KlipyGif>>(
              future: _results,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text(L10n.of(context).oopsSomethingWentWrong),
                  );
                }
                final gifs = snapshot.data;
                if (gifs == null) {
                  return const Center(
                    child: CircularProgressIndicator.adaptive(),
                  );
                }
                if (gifs.isEmpty) {
                  return Center(child: Text(L10n.of(context).nothingFound));
                }
                return GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 160,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                  ),
                  itemCount: gifs.length,
                  itemBuilder: (context, i) => Tooltip(
                    message: gifs[i].title,
                    child: InkWell(
                      onTap: () => widget.onSelected(gifs[i]),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          gifs[i].previewUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
