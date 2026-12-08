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
    final group = [room, ...room.client.mergedWith(room.id)];
    final unreadRooms = group.where((r) => r.isUnread).toList();
    final unread = unreadRooms.isNotEmpty;
    final count = unreadRooms.fold<int>(
      0,
      (sum, r) => sum + (r.notificationCount > 0 ? r.notificationCount : 1),
    );
    // Newest unread message, shown in a bubble over the avatar like Beeper.
    final preview = unread
        ? (unreadRooms..sort(
                (a, b) => b.latestEventReceivedTime.compareTo(
                  a.latestEventReceivedTime,
                ),
              ))
              .first
              .lastEvent
              ?.calcLocalizedBody(
                MatrixLocals(L10n.of(context)),
                hideReply: true,
                hideEdit: true,
                plaintextBody: true,
                removeMarkdown: true,
              )
              .replaceAll(RegExp(r'\s*\n\s*'), ' ')
        : null;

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
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  Avatar(
                    mxContent: room.avatar,
                    name: name,
                    size: 44,
                    presenceUserId: room.directChatMatrixID,
                  ),
                  if (preview != null && preview.isNotEmpty)
                    Positioned(
                      top: -6,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 84),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.dividerColor),
                        ),
                        child: Text(
                          preview,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 10, height: 1.15),
                        ),
                      ),
                    ),
                ],
              ),
              Row(
                mainAxisSize: .min,
                spacing: 4,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: unread ? FontWeight.bold : null,
                      ),
                    ),
                  ),
                  if (unread)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
