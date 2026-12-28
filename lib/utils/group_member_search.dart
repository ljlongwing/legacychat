// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:matrix/matrix.dart';

const _inTheChat = [Membership.join, Membership.invite];

/// LJ fork: searching a person's name also finds the groups they are in.
extension GroupMemberSearch on Client {
  /// [rooms] whose name contains [filter] (lower case), then the groups with a
  /// member of that name.
  List<Room> searchChats(
    List<Room> rooms,
    String filter,
    MatrixLocalizations i18n,
  ) {
    final byName = <Room>[];
    final byMember = <Room>[];
    // Someone merged under a name of the user's choice is found by it too.
    final renamed = {
      for (final group in mergedGroups)
        if (group.name?.toLowerCase().contains(filter) ?? false)
          for (final id in group.rooms)
            ?getRoomById(RoomId(id))?.directChatMatrixID,
    };
    for (final room in rooms) {
      if (room.mergedDisplayname(i18n).toLowerCase().contains(filter)) {
        byName.add(room);
      } else if (!room.isDirectChat) {
        final bots = room.bridgeBotIds;
        if (room
            .getParticipants(_inTheChat)
            .any(
              (u) =>
                  u.id != userID &&
                  !bots.contains(u.id) &&
                  (renamed.contains(u.id) ||
                      u
                          .calcDisplayname(i18n: i18n)
                          .toLowerCase()
                          .contains(filter)),
            )) {
          byMember.add(room);
        }
      }
    }
    return [...byName, ...byMember];
  }

  /// Members are only known for chats opened before, so get the rest: from this
  /// device where stored, else once from the server. [onProgress] runs as
  /// groups become searchable.
  Future<void> loadGroupMembers(void Function() onProgress) async {
    final groups = rooms
        .where(
          (r) =>
              r.membership == Membership.join &&
              !r.isSpace &&
              !r.isDirectChat &&
              // shortcut: groups over 500 people match only on members already
              // loaded, raise if someone uses big public rooms.
              r.peopleCount <= 500,
        )
        .toList();
    for (var i = 0; i < groups.length; i += 10) {
      await Future.wait(
        groups.skip(i).take(10).map((room) async {
          try {
            await room.requestParticipants(_inTheChat, true, true);
          } catch (e, s) {
            Logs().w('Could not load the members of a group', e, s);
          }
        }),
      );
      onProgress();
    }
  }
}
