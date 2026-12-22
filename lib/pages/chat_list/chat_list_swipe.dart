// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: swipe a chat row to show buttons (like NextSMS): right shows
// Call / Mute / Read, left shows Pin / Archive. A swipe alone does nothing.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/widgets/chat_actions.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher.dart';

class ChatListSwipe extends StatelessWidget {
  final Room room;
  final Room? space;
  final ChatListController controller;
  final Widget child;

  const ChatListSwipe({
    super.key,
    required this.room,
    required this.space,
    required this.controller,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final group = [room, ...room.client.mergedWith(room.id)];
    final number = group
        .map((r) => r.client.dialableNumberFor(r.directChatMatrixID))
        .nonNulls
        .firstOrNull;
    final muted = room.pushRuleState != PushRuleState.notify;
    final unread = room.isUnreadOrInvited;

    SlidableAction button(
      IconData icon,
      String label,
      Color color,
      void Function() onTap,
    ) => SlidableAction(
      onPressed: (_) => onTap(),
      icon: icon,
      label: label,
      backgroundColor: color,
      foregroundColor: scheme.onPrimary,
    );
    void run(ChatContextAction a) => controller.runChatAction(room, a, space);

    return Slidable(
      key: ValueKey('swipe_${room.id}'),
      groupTag: 'chat_list',
      startActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: number == null ? 0.4 : 0.6,
        children: [
          if (number != null)
            button(
              Icons.phone_outlined,
              'Call',
              Colors.green.shade700,
              () => launchUrl(Uri(scheme: 'tel', path: number)),
            ),
          button(
            muted
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            muted ? 'Unmute' : 'Mute',
            Colors.blueGrey.shade600,
            () => run(ChatContextAction.mute),
          ),
          button(
            unread
                ? Icons.mark_chat_read_outlined
                : Icons.mark_chat_unread_outlined,
            unread ? 'Read' : 'Unread',
            scheme.primary,
            () => unread
                ? Future.wait(group.map(_markRead))
                : run(ChatContextAction.markUnread),
          ),
        ],
      ),
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.4,
        children: [
          button(
            room.isFavourite ? Icons.push_pin : Icons.push_pin_outlined,
            room.isFavourite ? 'Unpin' : 'Pin',
            Colors.orange.shade800,
            () => run(ChatContextAction.favorite),
          ),
          button(
            room.isInboxArchived
                ? Icons.unarchive_outlined
                : Icons.archive_outlined,
            room.isInboxArchived ? 'Unarchive' : 'Archive',
            Colors.teal.shade700,
            () => run(ChatContextAction.archive),
          ),
        ],
      ),
      child: child,
    );
  }

  /// Read up to the newest message; incognito keeps the receipt private.
  static Future<void> _markRead(Room r) async {
    if (r.markedUnread) await r.markUnread(false);
    final last = r.lastEvent?.eventId;
    if (last == null || !last.isValidMatrixIdStrict()) return;
    await r.setReadMarker(
      last,
      mRead: last,
      public: !AppSettings.incognito.value,
    );
  }
}
