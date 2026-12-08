// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: pinned chats as a grid of avatars above the list, like Beeper.
class PinnedChatsRow extends StatelessWidget {
  final List<Room> rooms;
  final ChatListController controller;

  const PinnedChatsRow({
    super.key,
    required this.rooms,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        children: [
          for (final room in rooms)
            _PinnedChat(room: room, controller: controller),
        ],
      ),
    );
  }
}

class _PinnedChat extends StatelessWidget {
  final Room room;
  final ChatListController controller;

  const _PinnedChat({required this.room, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = room.mergedDisplayname(MatrixLocals(L10n.of(context)));
    // Beeper shows first names for people.
    final label = room.isDirectChat ? name.split(' ').first : name;
    final active =
        controller.activeChat == room.id ||
        room.client
            .mergedWith(room.id)
            .any((r) => r.id == controller.activeChat);
    final unread = [
      room,
      ...room.client.mergedWith(room.id),
    ].any((r) => r.isUnread);

    return Builder(
      builder: (context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => controller.onChatTap(room),
        onLongPress: () => controller.chatContextAction(room, context),
        onSecondaryTap: () => controller.chatContextAction(room, context),
        child: Container(
          width: 72,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: active ? theme.colorScheme.secondaryContainer : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: .min,
            spacing: 4,
            children: [
              Badge(
                isLabelVisible: unread,
                smallSize: 10,
                backgroundColor: theme.colorScheme.primary,
                child: Avatar(
                  mxContent: room.avatar,
                  name: name,
                  size: 44,
                  presenceUserId: room.directChatMatrixID,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: unread ? FontWeight.bold : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
