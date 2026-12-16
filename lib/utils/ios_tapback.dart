// LJ fork: iPhone "tapback" reactions arrive over SMS as plain text, e.g.
// `Laughed at an image` or `Loved “see you at 6”`; Google Messages sends
// `😆 to “see you at 6”`. Match each to the message
// it reacts to so the timeline can show it as a reaction instead of a line.
// Display-only: the underlying events are not changed.

import 'package:matrix/matrix.dart';

class IosTapback {
  final String emoji;

  /// Quoted text being reacted to (null for media).
  final String? quote;

  /// Media kind ("image", "video", ...) being reacted to (null for text).
  final String? media;

  const IosTapback(this.emoji, {this.quote, this.media});
}

const _verbs = {
  'Loved': '❤️',
  'Liked': '👍',
  'Disliked': '👎',
  'Laughed at': '😂',
  'Emphasized': '‼️',
  'Questioned': '❓',
};

final _verbRe = RegExp(
  r'^(Loved|Liked|Disliked|Laughed at|Emphasized|Questioned) (.+)$',
  dotAll: true,
);
final _reactedRe = RegExp(r'^Reacted (\S+) to (.+)$', dotAll: true);
// Google Messages: an emoji (no letters or digits) then ` to `.
final _googleRe = RegExp(
  r'^([^\p{L}\p{N}\s"“]{1,16}) to (.+)$',
  unicode: true,
  dotAll: true,
);
final _quoteRe = RegExp(r'^[“"](.*)[”"]$', dotAll: true);
final _mediaRe = RegExp(
  r'^an? (image|photo|picture|video|movie|gif|attachment|audio message|sticker)$',
  caseSensitive: false,
);

IosTapback? parseIosTapback(String body) {
  final text = body.trim();
  String emoji;
  String target;
  final v = _verbRe.firstMatch(text);
  if (v != null) {
    emoji = _verbs[v.group(1)]!;
    target = v.group(2)!;
  } else {
    final r = _reactedRe.firstMatch(text) ?? _googleRe.firstMatch(text);
    if (r == null) return null;
    emoji = r.group(1)!;
    target = r.group(2)!;
  }
  final q = _quoteRe.firstMatch(target);
  if (q != null) return IosTapback(emoji, quote: q.group(1));
  final m = _mediaRe.firstMatch(target);
  if (m != null) return IosTapback(emoji, media: m.group(1)!.toLowerCase());
  return null;
}

const _mediaTypes = {
  'image': {MessageTypes.Image, MessageTypes.Sticker},
  'photo': {MessageTypes.Image},
  'picture': {MessageTypes.Image},
  'sticker': {MessageTypes.Sticker, MessageTypes.Image},
  'gif': {MessageTypes.Image, MessageTypes.Video},
  'video': {MessageTypes.Video},
  'movie': {MessageTypes.Video},
  'audio message': {MessageTypes.Audio},
  'attachment': {
    MessageTypes.Image,
    MessageTypes.Video,
    MessageTypes.Audio,
    MessageTypes.File,
    MessageTypes.Sticker,
  },
};

String _norm(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

bool _quoteMatches(String quote, String body) {
  final q = _norm(quote);
  final b = _norm(body);
  if (q.isEmpty) return false;
  if (q.endsWith('…') || q.endsWith('...')) {
    final prefix = q.replaceFirst(RegExp(r'(…|\.\.\.)$'), '').trimRight();
    return prefix.isNotEmpty && b.startsWith(prefix);
  }
  // Google quotes only the link of a "text + link" message.
  return b == q || (q.length >= 12 && b.contains(q));
}

class TapbackIndex {
  /// Target event id → tapback events reacting to it.
  final Map<String, List<(Event, IosTapback)>> byTarget = {};

  /// Tapback event ids that were matched (hidden from the timeline).
  final Set<String> hidden = {};
}

final _cache = Expando<(int, String?, TapbackIndex)>();

/// [events] newest first, as in Timeline.events.
TapbackIndex tapbackIndex(List<Event> events) {
  final sig = (events.length, events.firstOrNull?.eventId);
  final cached = _cache[events];
  if (cached != null && cached.$1 == sig.$1 && cached.$2 == sig.$2) {
    return cached.$3;
  }
  final index = TapbackIndex();

  // Bridges fill in media by editing a placeholder: use the latest edit.
  final edited = <String, Map<String, Object?>>{};
  for (final e in events) {
    if (e.relationshipType != RelationshipTypes.edit) continue;
    final target = e.relationshipEventId;
    final nc = e.content.tryGetMap<String, Object?>('m.new_content');
    if (target != null && nc != null) edited.putIfAbsent(target, () => nc);
  }
  Map<String, Object?> contentOf(Event e) => edited[e.eventId] ?? e.content;

  bool isMessage(Event e) =>
      (e.type == EventTypes.Message || e.type == EventTypes.Sticker) &&
      e.relationshipType != RelationshipTypes.edit &&
      e.relationshipType != RelationshipTypes.reaction &&
      !e.redacted;

  for (var i = 0; i < events.length; i++) {
    final t = events[i];
    if (!isMessage(t)) continue;
    final c = contentOf(t);
    if (c['msgtype'] != MessageTypes.Text) continue;
    final tb = parseIosTapback(c.tryGet<String>('body') ?? '');
    if (tb == null) continue;
    final end = i + 200 < events.length ? i + 200 : events.length;
    for (var j = i + 1; j < end; j++) {
      final cand = events[j];
      if (!isMessage(cand)) continue;
      final cc = contentOf(cand);
      final type = cand.type == EventTypes.Sticker
          ? MessageTypes.Sticker
          : cc.tryGet<String>('msgtype');
      final body = cc.tryGet<String>('body') ?? '';
      if (type == MessageTypes.Text && parseIosTapback(body) != null) continue;
      final ok = tb.quote != null
          ? {
                  MessageTypes.Text,
                  MessageTypes.Notice,
                  MessageTypes.Emote,
                }.contains(type) &&
                _quoteMatches(tb.quote!, body)
          : (_mediaTypes[tb.media] ?? const {}).contains(type);
      if (!ok) continue;
      index.byTarget.putIfAbsent(cand.eventId, () => []).add((t, tb));
      index.hidden.add(t.eventId);
      break;
    }
  }
  _cache[events] = (sig.$1, sig.$2, index);
  return index;
}

/// One line for a tapback shown on its own, e.g. `Reacted 😆 to “As the…”`.
String tapbackLine(IosTapback tb) =>
    'Reacted ${tb.emoji} to ${tb.quote != null ? '“${tb.quote}”' : 'a ${tb.media}'}';
