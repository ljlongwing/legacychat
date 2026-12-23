// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/utils/custom_chat_avatar.dart';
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

  /// Pinned order lives in the m.favourite tag's `order` (0..1), so every
  /// device sorts the same way.
  static List<Room> sortByPinOrder(List<Room> rooms) {
    final sorted = List.of(rooms);
    mergeSort(
      sorted,
      compare: (Room a, Room b) => (a.tags[TagType.favourite]?.order ?? 2)
          .compareTo(b.tags[TagType.favourite]?.order ?? 2),
    );
    return sorted;
  }

  /// Dropping [draggedId] on [targetId] moves it into the target's place.
  Future<void> _move(String draggedId, String targetId) async {
    if (draggedId == targetId) return;
    final ids = rooms.map((r) => r.id).toList();
    final to = ids.indexOf(RoomId(targetId));
    ids.remove(draggedId);
    ids.insert(to, RoomId(draggedId));
    final n = ids.length;
    await Future.wait([
      for (final (i, id) in ids.indexed)
        if (rooms
                .firstWhere((r) => r.id == id)
                .tags[TagType.favourite]
                ?.order !=
            (i + 1) / (n + 1))
          rooms
              .firstWhere((r) => r.id == id)
              .addTag(TagType.favourite, order: (i + 1) / (n + 1)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        children: [
          for (final room in rooms)
            DragTarget<String>(
              onWillAcceptWithDetails: (d) => d.data != room.id,
              onAcceptWithDetails: (d) => _move(d.data, room.id),
              builder: (context, candidates, _) {
                final tile = _PinnedChat(room: room, controller: controller);
                return Draggable<String>(
                  data: room.id,
                  feedback: Material(
                    color: Colors.transparent,
                    child: Opacity(opacity: 0.8, child: tile),
                  ),
                  childWhenDragging: Opacity(opacity: 0.3, child: tile),
                  child: candidates.isEmpty
                      ? tile
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            ),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: tile,
                        ),
                );
              },
            ),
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
    // In one network's view, only that network's messages count.
    final unreadRooms = [
      room,
      ...room.client.mergedWith(room.id).where(controller.isInActiveNetwork),
    ].where((r) => r.isUnread).toList();
    final unread = unreadRooms.isNotEmpty;
    final count = unreadRooms.fold<int>(
      0,
      (sum, r) => sum + (r.notificationCount > 0 ? r.notificationCount : 1),
    );
    final mentioned = unreadRooms.any((r) => r.highlightCount > 0);
    final showNumber = AppSettings.showUnreadCounts.value || mentioned;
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

    final avatarSize = (44 * AppSettings.avatarSizeFactor.value)
        .roundToDouble();
    return Builder(
      builder: (context) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => controller.onChatTap(room),
        onLongPress: () => controller.chatContextAction(room, context),
        onSecondaryTap: () => controller.chatContextAction(room, context),
        child: Container(
          // Grows with the profile picture size setting, like the chat rows.
          width: math.max(72, avatarSize + 12),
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
                    icon: room.isDirectChat ? null : Icons.group,
                    mxContent: room.displayAvatar,
                    name: name,
                    size: avatarSize,
                    presenceUserId: room.directChatMatrixID,
                  ),
                  if (AppSettings.pinnedPreview.value &&
                      preview != null &&
                      preview.isNotEmpty)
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
                  // Same as the chat list: a dot unless counts are on or
                  // someone mentioned you (then a red count).
                  if (unread && !showNumber)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                  if (unread && showNumber)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: mentioned
                            ? theme.colorScheme.error
                            : theme.colorScheme.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$count',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          color: mentioned
                              ? theme.colorScheme.onError
                              : theme.colorScheme.onPrimary,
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
