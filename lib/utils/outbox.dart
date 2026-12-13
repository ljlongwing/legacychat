import 'dart:async';

import 'package:matrix/matrix.dart';

/// LJ fork: messages that failed to send while offline are resent
/// automatically once the connection is back (oldest first), instead of
/// waiting for a manual "send again".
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

  /// Flushes on the first successful sync after start-up and after every
  /// sync error (no connection), not on every sync.
  static StreamSubscription<SyncStatusUpdate> attach(Client client) {
    var flushNext = true;
    var busy = false;
    return client.onSyncStatus.stream.listen((update) async {
      if (update.status == SyncStatus.error) flushNext = true;
      if (update.status != SyncStatus.finished || !flushNext || busy) return;
      flushNext = false;
      busy = true;
      try {
        await _flush(client);
      } finally {
        busy = false;
      }
    });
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
