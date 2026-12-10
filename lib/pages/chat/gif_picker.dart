// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// LJ fork: GIF search powered by KLIPY. A key set in Settings wins;
/// otherwise the one passed at build time (--dart-define-from-file), which
/// keeps it out of the public repo.
const _builtInKlipyKey = String.fromEnvironment('KLIPY_API_KEY');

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
  final uri = Uri.https(
    'api.klipy.com',
    '/api/v1/${GifPicker.apiKey}/gifs/$path',
    {'per_page': '48', if (path == 'search') 'q': query.trim()},
  );
  final resp = await http.get(uri);
  if (resp.statusCode != 200) throw Exception('KLIPY ${resp.statusCode}');
  final items = (jsonDecode(resp.body)['data']['data'] as List)
      .cast<Map<String, dynamic>>();
  return items.map(KlipyGif.fromJson).whereType<KlipyGif>().toList();
}

class GifPicker extends StatefulWidget {
  final void Function(KlipyGif gif) onSelected;
  const GifPicker({required this.onSelected, super.key});

  static String get apiKey {
    final own = AppSettings.klipyApiKey.value.trim();
    return own.isNotEmpty ? own : _builtInKlipyKey;
  }

  static bool get hasBuiltInKey => _builtInKlipyKey.isNotEmpty;

  static bool get available => apiKey.isNotEmpty;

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
