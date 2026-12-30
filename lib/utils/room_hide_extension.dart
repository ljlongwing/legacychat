// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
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

  /// Snoozed: archived, and brought back (marked unread) at this time.
  DateTime? get snoozeUntil {
    final ms = _hide.tryGet<int>('snooze_until');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> _setHide(Map<String, Object?> content) async {
    final userId = client.userID!;
    await client.setAccountDataPerRoom(userId, id, _hideKey, content);
  }

  Future<void> setInboxArchived(bool archived, {DateTime? snoozeUntil}) async {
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
      if (snoozeUntil != null) {
        content['snooze_until'] = snoozeUntil.millisecondsSinceEpoch;
      } else {
        content.remove('snooze_until');
      }
    } else {
      content.remove('archived_at');
      content.remove('snooze_until');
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
final _waking = <String>{};

/// LJ fork: bring snoozed chats back, marked unread, once their time is up.
/// shortcut: runs on sync, so the phone only wakes a chat when the app syncs
/// (no push at the snooze time); add a delayed event if that's not enough.
void wakeSnoozedRooms(Client client) {
  final now = DateTime.now();
  for (final room in client.rooms) {
    final until = room.snoozeUntil;
    if (until == null || until.isAfter(now) || !_waking.add(room.id)) continue;
    // A newer message already brought it back: just drop the snooze.
    final stillHidden = room.isInboxArchived;
    room
        .setInboxArchived(false)
        .then((_) => stillHidden ? room.markUnread(true) : null)
        .catchError((e) => Logs().w('Waking snoozed room failed', e))
        .whenComplete(() => _waking.remove(room.id));
  }
}

// Once per app run, so a receipt that doesn't stick can't loop every sync.
final _triedNeverRead = <String>{};

/// LJ fork: an archived room stays hidden while its new events predate the
/// archive point (bridge backfill), and a blocked one always, but the server
/// still counts them as unread. Mark such rooms read so no badge counts, and
/// no notification shows, what can't be seen.
/// Also: Synapse's push badge counts the invite in a room the user never sent
/// a receipt in (bridge-created rooms) though sync shows 0, so give those a
/// receipt too.
void markHiddenArchivedRoomsRead(Client client) {
  for (final room in client.rooms) {
    final last = room.lastEvent;
    final hiddenUnread = room.isHiddenFromInbox && room.notificationCount > 0;
    final neverRead =
        room.membership == Membership.join &&
        room.notificationCount == 0 &&
        !room.markedUnread &&
        room.receiptState.global.latestOwnReceipt == null;
    if (hiddenUnread &&
        last != null &&
        last.eventId.startsWith('\$') &&
        _markingRead.add(room.id)) {
      room
          .setReadMarker(last.eventId, mRead: last.eventId, public: false)
          .catchError((e) => Logs().w('Mark hidden room read failed', e))
          .whenComplete(() => _markingRead.remove(room.id));
    } else if (neverRead && _triedNeverRead.add(room.id)) {
      // Rooms with only membership events have no lastEvent: ask the server.
      client
          .getRoomEvents(room.id, Direction.b, limit: 1)
          .then((r) {
            final last = r.chunk.firstOrNull;
            // Someone's first message in a chat just made can get here before
            // the unread count does: that one is for the user to read.
            if (last != null &&
                last.stateKey == null &&
                last.senderId != client.userID &&
                DateTime.now().difference(last.originServerTs) <
                    const Duration(hours: 1)) {
              return null;
            }
            final id = last?.eventId;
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
/// shortcut: age is the only signal (bridges don't mark backfill). The cutoff
/// is a setting (default 1 h, 0 = notify everything) because a phone offline
/// for longer gets real messages from that gap silently.
bool isTooOldToNotify(Event event) {
  final minutes = AppSettings.oldNotifyCutoff.value;
  return minutes > 0 &&
      DateTime.now().difference(event.originServerTs) >
          Duration(minutes: minutes);
}
