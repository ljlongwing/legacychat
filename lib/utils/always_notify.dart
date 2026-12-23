// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: chats that get through Do Not Disturb, quiet hours and "Only
/// pinned chats". Kept in account data so every device agrees.
extension AlwaysNotify on Room {
  static const accountDataType = 'io.github.ljlongwing.always_notify';

  Set<String> get _always => {
    ...?(client.accountData[accountDataType]?.content['rooms'] as List?)
        ?.whereType<String>(),
  };

  /// This chat and the ones merged with it: they act as one contact.
  List<String> get contactRoomIds => [
    id,
    ...client.mergedWith(id).map((r) => r.id),
  ];

  bool get alwaysNotify => contactRoomIds.any(_always.contains);

  Future<void> setAlwaysNotify(bool on) async {
    final rooms = _always;
    on ? rooms.addAll(contactRoomIds) : rooms.removeAll(contactRoomIds);
    final content = {'rooms': rooms.toList()};
    await client.setAccountData(client.userID!, accountDataType, content);
    // Don't wait for the sync: a second change right after this one would
    // start from the old list and undo it.
    client.accountData[accountDataType] = BasicEvent(
      type: accountDataType,
      content: content,
    );
  }
}

extension AlwaysNotifyChats on Client {
  /// Everyone set to "Always notify", a merged contact once.
  List<Room> get alwaysNotifyChats => rooms
      .where((r) => r.membership == Membership.join && r.alwaysNotify)
      .toList()
      .collapseMerged();
}
