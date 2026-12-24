import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: count which reactions are sent, so the hover bar and the
/// long-press bar can offer the most used. Kept in account data so every
/// device offers the same ones.
abstract class ReactionUsage {
  static const accountDataType = 'io.github.ljlongwing.reaction_counts';
  // This device's own counts from before 2026.12.29: the starting point.
  static const _oldKey = 'tech.mylegacy.reaction_counts';

  static Map<String, int> _counts(Client client) {
    final synced = client.accountData[accountDataType]?.content['counts'];
    final counts =
        synced ?? jsonDecode(AppSettings.store.getString(_oldKey) ?? '{}');
    return {
      if (counts is Map)
        for (final e in counts.entries)
          if (e.value case final int n) e.key as String: n,
    };
  }

  static Future<void> count(Client client, String emoji) async {
    final counts = _counts(client);
    counts[emoji] = (counts[emoji] ?? 0) + 1;
    final content = {'counts': counts};
    // Don't wait for the sync: the next reaction would start from old counts.
    client.accountData[accountDataType] = BasicEvent(
      type: accountDataType,
      content: content,
    );
    try {
      await client.setAccountData(client.userID!, accountDataType, content);
    } catch (e, s) {
      Logs().w('Could not save reaction counts', e, s);
    }
  }

  /// The five most used, topped up from the defaults until there is history.
  static List<String> top(Client client) {
    // Stickers (mxc:) can't be shown as text on the bar.
    final used =
        _counts(client).entries.where((e) => !e.key.startsWith('mxc:')).toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return {
      ...used.map((e) => e.key),
      ...AppConfig.defaultReactions,
    }.take(5).toList();
  }
}

extension CountedReaction on Room {
  Future<String?> sendCountedReaction(
    String eventId,
    String emoji, {
    String? shortcode,
  }) {
    unawaited(ReactionUsage.count(client, emoji));
    return sendReaction(EventId(eventId), emoji, shortcode: shortcode);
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
