// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: how long a message waits before the chat counts as unanswered.
const waitingOnMeAfter = Duration(hours: 2);

const _messageTypes = {
  EventTypes.Message,
  EventTypes.Sticker,
  EventTypes.Encrypted,
};

/// A 1:1 chat whose newest message (across a merged contact's networks) is
/// from them and has gone unanswered for [waitingOnMeAfter], read or not.
bool isWaitingOnMe(Room room, DateTime now) {
  if (!room.isDirectChat) return false;
  final last = [room, ...room.client.mergedWith(room.id)]
      .map((r) => r.lastEvent)
      .whereType<Event>()
      .fold<Event?>(
        null,
        (a, b) =>
            a == null || b.originServerTs.isAfter(a.originServerTs) ? b : a,
      );
  return last != null &&
      _messageTypes.contains(last.type) &&
      last.senderId != room.client.userID &&
      now.difference(last.originServerTs) >= waitingOnMeAfter;
}
