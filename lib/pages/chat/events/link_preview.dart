import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../utils/url_launcher.dart';
import '../../../widgets/mxc_image.dart';

/// LJ fork: a title/description/image card under a message with a link.
/// Uses the preview the bridge bundled into the message (MSC4095, as Beeper's
/// bridges send it), else asks our homeserver to fetch one.
class LinkPreview extends StatefulWidget {
  final Event event;
  final Color textColor;

  const LinkPreview({required this.event, required this.textColor, super.key});

  static final _url = RegExp(r'''https?://[^\s<>"']+''', caseSensitive: false);

  /// null: no bundled key, look the link up. Empty: sender said no preview.
  static List? _bundled(Event e) {
    for (final key in const ['m.url_previews', 'com.beeper.linkpreviews']) {
      final list = e.content[key];
      if (list is List) return list;
    }
    return null;
  }

  static String? firstUrl(String text) => _url
      .firstMatch(text)
      ?.group(0)
      ?.replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');

  static bool has(Event e) {
    final bundled = _bundled(e);
    if (bundled != null) return bundled.whereType<Map>().isNotEmpty;
    return firstUrl(e.body) != null;
  }

  static final Map<String, Future<Map<String, Object?>?>> _fetched = {};

  static Future<Map<String, Object?>?> _fetch(Client client, String url) =>
      _fetched[url] ??= client
          .getUrlPreviewAuthed(Uri.parse(url))
          .then<Map<String, Object?>?>((p) => p.toJson())
          .catchError((Object e) {
            Logs().v('No link preview for $url', e);
            return null;
          });

  @override
  State<LinkPreview> createState() => _LinkPreviewState();
}

class _LinkPreviewState extends State<LinkPreview> {
  late Future<Map<String, Object?>?> _preview = _load();

  @override
  void didUpdateWidget(LinkPreview old) {
    super.didUpdateWidget(old);
    if (old.event.eventId != widget.event.eventId ||
        old.event.body != widget.event.body) {
      _preview = _load();
    }
  }

  Future<Map<String, Object?>?> _load() async {
    final bundled = LinkPreview._bundled(widget.event);
    if (bundled != null) {
      final first = bundled.whereType<Map>().firstOrNull;
      return first == null ? null : Map<String, Object?>.from(first);
    }
    final url = LinkPreview.firstUrl(widget.event.body);
    if (url == null) return null;
    final p = await LinkPreview._fetch(widget.event.room.client, url);
    return p == null ? null : {'matched_url': url, ...p};
  }

  Widget? _image(Map<String, Object?> p) {
    // Flutter can't draw SVG (often just a site logo); skip rather than show a
    // broken box.
    if ('${p['og:image:type']}'.contains('svg')) return null;
    final enc = p['beeper:image:encryption'];
    if (enc is Map && enc['url'] is String) {
      final e = widget.event;
      return MxcImage(
        event: Event(
          content: {'msgtype': MessageTypes.Image, 'body': '', 'file': enc},
          type: EventTypes.Message,
          eventId: '${e.eventId}#preview',
          senderId: e.senderId,
          originServerTs: e.originServerTs,
          room: e.room,
        ),
        isThumbnail: false,
        fit: BoxFit.cover,
        placeholder: (_) => const SizedBox.shrink(),
      );
    }
    final img = p['og:image'];
    if (img is String && img.startsWith('mxc://')) {
      return MxcImage(
        uri: Uri.parse(img),
        isThumbnail: false,
        fit: BoxFit.cover,
        placeholder: (_) => const SizedBox.shrink(),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _preview,
      builder: (context, snap) {
        final p = snap.data;
        String? str(String k) {
          final v = p?[k];
          return v is String && v.trim().isNotEmpty ? v.trim() : null;
        }

        final title = str('og:title');
        final description = str('og:description');
        if (p == null || (title == null && description == null)) {
          return const SizedBox.shrink();
        }
        final url =
            str('matched_url') ??
            str('og:url') ??
            LinkPreview.firstUrl(widget.event.body);
        final site = str('og:site_name') ?? Uri.tryParse(url ?? '')?.host;
        final image = _image(p);
        final color = widget.textColor;

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Material(
            color: color.withAlpha(20),
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: url == null
                  ? null
                  : () => UrlLauncher(context, url).launchUrl(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (image != null)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 160),
                      child: image,
                    ),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (site != null)
                          Text(
                            site,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color.withAlpha(170),
                              fontSize: 12,
                            ),
                          ),
                        if (title != null)
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        if (description != null)
                          Text(
                            description,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: color.withAlpha(200),
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
