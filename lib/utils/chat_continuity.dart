// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: on some networks adding someone to a group makes a new group (a
// group text, for one), so the conversation carries on in another chat with
// none of its history. The two chats are linked here, in this account's own
// data for each room: nothing is sent to the chat, and every device of the
// account sees the link.

import 'package:matrix/matrix.dart';

const _continuityKey = 'io.github.ljlongwing.chat_continuity';

extension ChatContinuity on Room {
  /// The chat this one carries on from, if it is still known.
  Room? get continuesFrom => _linked('from');

  /// The chat this one carries on in, if it is still known.
  Room? get continuedIn => _linked('to');

  Room? _linked(String direction) {
    final id = roomAccountData[_continuityKey]?.content[direction];
    return id is String ? client.getRoomById(RoomId(id)) : null;
  }

  Future<void> _link(String direction, String roomId) {
    final content = Map<String, Object?>.from(
      roomAccountData[_continuityKey]?.content ?? const {},
    );
    content[direction] = roomId;
    return client.setAccountDataPerRoom(
      client.userID!,
      id,
      _continuityKey,
      content,
    );
  }

  /// Records that this chat carries on in [next].
  Future<void> continueIn(Room next) async {
    if (next.id == id) return;
    await _link('to', next.id);
    await next._link('from', id);
  }
}
