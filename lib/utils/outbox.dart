import 'dart:async';
import 'dart:convert';

import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// LJ fork: messages that failed to send while offline are resent
/// automatically once the connection is back (oldest first), instead of
/// waiting for a manual "send again". Chats marked read offline are read on
/// the device at once; the read marker is kept here and sent later.
class Outbox {
  /// Older failures stay "Not sent": resending them now could be out of date.
  static const maxAge = Duration(hours: 24);

  /// Own failed events, oldest first, no older than [maxAge].
  /// [pending] is newest first, as the database returns it.
  static List<Event> toResend(
    Iterable<Event> pending,
    String? ownUserId,
    DateTime now,
  ) => pending
      .where(
        (e) =>
            e.status.isError &&
            e.senderId == ownUserId &&
            now.difference(e.originServerTs) <= maxAge,
      )
      .toList()
      .reversed
      .toList();

  static const _readsKey = 'io.github.ljlongwing.pending_read_markers';
  static SharedPreferences? _store;

  /// Once at start-up: offline read markers are saved in [store], so they
  /// survive the app being closed before the connection is back.
  static void init(SharedPreferences store) {
    _store = store;
    Room.onReadMarkerOffline = (room, eventId, mRead, public) => _saveReads(
      _pendingReads()
        ..[_readKey(room.client, room.id)] = {
          'e': eventId,
          'r': mRead,
          'p': public,
        },
    );
  }

  static String _readKey(Client client, String roomId) =>
      '${client.clientName}|$roomId';

  static Map<String, dynamic> _pendingReads() {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(_store?.getString(_readsKey) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  static void _saveReads(Map<String, dynamic> reads) =>
      _store?.setString(_readsKey, jsonEncode(reads));

  static bool _hasPendingReads(Client client) =>
      _pendingReads().keys.any((k) => k.startsWith('${client.clientName}|'));

  /// Flushes on the first successful sync after start-up, after every sync
  /// error (no connection) and while read markers are waiting.
  static StreamSubscription<SyncStatusUpdate> attach(Client client) {
    var flushNext = true;
    var busy = false;
    return client.onSyncStatus.stream.listen((update) async {
      if (update.status == SyncStatus.error) flushNext = true;
      if (update.status != SyncStatus.finished || busy) return;
      if (!flushNext && !_hasPendingReads(client)) return;
      flushNext = false;
      busy = true;
      try {
        await _flushReads(client);
        await _flush(client);
      } finally {
        busy = false;
      }
    });
  }

  static Future<void> _flushReads(Client client) async {
    final prefix = '${client.clientName}|';
    final pending = _pendingReads()
      ..removeWhere((k, _) => !k.startsWith(prefix));
    for (final entry in pending.entries) {
      final marker = Map<String, dynamic>.from(entry.value as Map);
      // Drop it unless a newer one was queued meanwhile; setReadMarker
      // queues it again if we're still offline.
      final all = _pendingReads();
      if ((all[entry.key] as Map?)?['e'] == marker['e']) {
        _saveReads(all..remove(entry.key));
      }
      final room = client.getRoomById(
        RoomId(entry.key.substring(prefix.length)),
      );
      if (room == null) continue;
      try {
        Logs().i('Outbox: sending read marker for ${room.id}');
        await room.setReadMarker(
          EventId(marker['e'] as String),
          mRead: marker['r'] as String?,
          public: marker['p'] as bool?,
        );
      } catch (e, s) {
        // The server refused it (e.g. left the room): nothing to retry.
        Logs().w('Outbox: read marker for ${room.id} refused', e, s);
      }
    }
  }

  static Future<void> _flush(Client client) async {
    for (final room in client.rooms.toList()) {
      final pending = await client.database.getEventList(
        room,
        onlySending: true,
      );
      for (final event in toResend(pending, client.userID, DateTime.now())) {
        try {
          Logs().i('Outbox: resending ${event.eventId} in ${room.id}');
          await event.sendAgain();
        } catch (e, s) {
          // e.g. a picture no longer in memory after a restart: stays "Not sent".
          Logs().w('Outbox: could not resend ${event.eventId}', e, s);
        }
      }
    }
  }
}
