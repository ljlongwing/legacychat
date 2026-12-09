// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// Per-room account data holding the archive/block state. Stored on the
/// server, so it syncs across all of the user's devices.
const _hideKey = 'im.fluffychat.hide';

extension RoomHideExtension on Room {
  Map<String, Object?> get _hide => roomAccountData[_hideKey]?.content ?? {};

  int get _lastTs => lastEvent?.type == EventTypes.refreshingLastEvent
      ? 0
      : lastEvent?.originServerTs.millisecondsSinceEpoch ?? 0;

  /// Blocked: hidden from every list except "Blocked", muted server-side.
  bool get isBlocked => _hide['blocked'] == true;

  /// Archived: hidden until a message newer than the archive point arrives.
  bool get isInboxArchived {
    final at = _hide.tryGet<int>('archived_at');
    return at != null && _lastTs <= at;
  }

  bool get isHiddenFromInbox => isBlocked || isInboxArchived;

  Future<void> _setHide(Map<String, Object?> content) async {
    final userId = client.userID!;
    await client.setAccountDataPerRoom(userId, id, _hideKey, content);
  }

  Future<void> setInboxArchived(bool archived) async {
    final content = Map<String, Object?>.of(_hide);
    if (archived) {
      // LJ fork: archiving marks the chat read, so it can't count anywhere.
      final last = lastEvent;
      if (notificationCount > 0 && last != null) {
        // Private: archiving isn't reading, contacts shouldn't see 'Read'.
        await setReadMarker(last.eventId, mRead: last.eventId, public: false);
      }
      // The last message's own timestamp, so client/server clock skew can't
      // hide a reply that arrives seconds later.
      content['archived_at'] = _lastTs;
    } else {
      content.remove('archived_at');
    }
    await _setHide(content);
  }

  Future<void> setBlocked(bool blocked) async {
    await setPushRuleState(
      blocked ? PushRuleState.dontNotify : PushRuleState.notify,
    );
    final content = Map<String, Object?>.of(_hide);
    if (blocked) {
      content['blocked'] = true;
    } else {
      content.remove('blocked');
    }
    await _setHide(content);
  }
}

final _markingRead = <String>{};
// Once per app run, so a receipt that doesn't stick can't loop every sync.
final _triedNeverRead = <String>{};

/// LJ fork: an archived room stays hidden while its new events predate the
/// archive point (bridge backfill), but the server still counts them as
/// unread. Mark such rooms read so no badge counts what can't be seen.
/// Also: Synapse's push badge counts the invite in a room the user never sent
/// a receipt in (bridge-created rooms) though sync shows 0, so give those a
/// receipt too.
void markHiddenArchivedRoomsRead(Client client) {
  for (final room in client.rooms) {
    final last = room.lastEvent;
    final archivedUnread = room.isInboxArchived && room.notificationCount > 0;
    final neverRead =
        room.membership == Membership.join &&
        room.notificationCount == 0 &&
        !room.markedUnread &&
        room.receiptState.global.latestOwnReceipt == null;
    if (archivedUnread &&
        last != null &&
        last.eventId.startsWith('\$') &&
        _markingRead.add(room.id)) {
      room
          .setReadMarker(last.eventId, mRead: last.eventId, public: false)
          .catchError((e) => Logs().w('Mark archived room read failed', e))
          .whenComplete(() => _markingRead.remove(room.id));
    } else if (neverRead && _triedNeverRead.add(room.id)) {
      // Rooms with only membership events have no lastEvent: ask the server.
      client
          .getRoomEvents(room.id, Direction.b, limit: 1)
          .then((r) {
            final id = r.chunk.firstOrNull?.eventId;
            // Housekeeping, not reading: never tell the contact via a bridge.
            if (id != null) {
              return room.setReadMarker(id, mRead: id, public: false);
            }
          })
          .catchError((e) => Logs().w('Mark never-read room read failed', e));
    }
  }
}

/// Bridges backfill history as ordinary events, which the server pushes like
/// new messages. Anything this old is history, not something to notify about.
/// shortcut: age is the only signal (bridges don't mark backfill); an hour
/// leaves room for pushes delayed by Doze/no signal. Raise if one gets lost.
bool isTooOldToNotify(Event event) =>
    DateTime.now().difference(event.originServerTs) > const Duration(hours: 1);
