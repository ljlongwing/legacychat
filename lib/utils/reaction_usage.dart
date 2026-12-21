import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: count which reactions are sent, so the hover bar can offer the
/// three most used (like Beeper).
abstract class ReactionUsage {
  static const _key = 'tech.mylegacy.reaction_counts';
  static const fallback = ['👍', '❤️', '💜'];

  static Map<String, int> _counts() {
    final raw = AppSettings.store.getString(_key);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map).map(
      (k, v) => MapEntry(k as String, v as int),
    );
  }

  static void count(String emoji) {
    final counts = _counts();
    counts[emoji] = (counts[emoji] ?? 0) + 1;
    AppSettings.store.setString(_key, jsonEncode(counts));
  }

  /// Most used first; topped up from [fallback] until there is history.
  static List<String> top3() {
    final used =
        (_counts().entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
            .map((e) => e.key)
            .toList();
    return [
      ...used,
      ...fallback.where((e) => !used.contains(e)),
    ].take(3).toList();
  }
}

extension CountedReaction on Room {
  Future<String?> sendCountedReaction(String eventId, String emoji) {
    ReactionUsage.count(emoji);
    return sendReaction(EventId(eventId), emoji);
  }
}

extension RemoveReactionOnce on Event {
  static final _removing = <String>{};

  /// Removes this own reaction once: a double click otherwise sends a second
  /// removal before the first is back from the server (bridges then report an
  /// error for it).
  Future<void> removeReaction() async {
    if (!_removing.add(eventId)) return;
    try {
      status.isSent ? await redactEvent() : await cancelSend();
    } catch (_) {
      _removing.remove(eventId);
      rethrow;
    }
  }
}
