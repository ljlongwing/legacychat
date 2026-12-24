// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: what you can do with a chat, shared by the chat list's long-press
// menu, its swipe buttons and the ⋮ menu inside a chat, so they can't differ.

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/send_later_dialog.dart';
import 'package:fluffychat/pages/chat_list/edit_merged_contact_dialog.dart';
import 'package:fluffychat/pages/chat_list/merge_contacts_dialog.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/custom_chat_avatar.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/network_block_dialogs.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

enum ChatContextAction {
  goToSpace,
  favorite,
  lowPriority,
  addTag,
  removeTag,
  markUnread,
  mute,
  leave,
  addToSpace,
  block,
  archive,
  snooze,
  remind,
  blockChat,
  networkBlock,
  networkBlockReport,
  networkUnblock,
  deleteOnNetwork,
  merge,
  chooseImage,
  resetImage,
  editMerged,
  alwaysNotify,
  notificationSound,
  readAloud,
  autoRead,
  // Submenus:
  notificationsMenu,
  remindMenu,
  organizeMenu,
  removeMenu,
}

/// The user's own tags on [room], as stored ("u.Banks").
Set<String> userTagsOf(Room room) => {
  for (final tag in room.tags.keys)
    if (tag.startsWith('u.')) tag,
};

PopupMenuItem<ChatContextAction> _item(
  ChatContextAction action,
  IconData icon,
  String label, {
  Color? color,
  bool submenu = false,
}) => PopupMenuItem(
  value: action,
  child: Row(
    children: [
      Icon(icon, color: color),
      const SizedBox(width: 12),
      Flexible(
        child: Text(label, style: TextStyle(color: color)),
      ),
      if (submenu) ...[
        const SizedBox(width: 12),
        const Icon(Icons.chevron_right_outlined, size: 20),
      ],
    ],
  ),
);

/// The long-press menu of [room] in the chat list.
List<PopupMenuEntry<ChatContextAction>> chatListMenuItems(
  BuildContext context,
  Room room,
) {
  final l10n = L10n.of(context);
  return [
    if (room.membership == Membership.join) ...[
      if (!room.isLowPriority)
        _item(
          ChatContextAction.favorite,
          room.isFavourite ? Icons.push_pin : Icons.push_pin_outlined,
          room.isFavourite ? l10n.unpin : l10n.pin,
        ),
      _item(
        ChatContextAction.markUnread,
        room.markedUnread
            ? Icons.mark_as_unread
            : Icons.mark_as_unread_outlined,
        room.markedUnread ? l10n.markAsRead : l10n.markAsUnread,
      ),
      _item(
        ChatContextAction.archive,
        room.isInboxArchived
            ? Icons.unarchive_outlined
            : Icons.archive_outlined,
        room.isInboxArchived ? l10n.unarchive : l10n.archive,
      ),
      if (PlatformInfos.isAndroid && room.isUnread)
        _item(
          ChatContextAction.readAloud,
          Icons.volume_up_outlined,
          'Read unread aloud',
        ),
    ],
    ...sharedChatMenuItems(context, room),
  ];
}

/// Edit contact and the submenus: the same in the chat list and in a chat.
List<PopupMenuEntry<ChatContextAction>> sharedChatMenuItems(
  BuildContext context,
  Room room,
) {
  final l10n = L10n.of(context);
  final red = Theme.of(context).colorScheme.onErrorContainer;
  if (room.membership != Membership.join) {
    final invite = room.membership == Membership.invite;
    return [
      _item(
        ChatContextAction.leave,
        Icons.delete_outlined,
        invite ? l10n.delete : l10n.leave,
        color: red,
      ),
      if (invite)
        _item(
          ChatContextAction.block,
          Icons.block_outlined,
          l10n.block,
          color: red,
        ),
    ];
  }
  return [
    if (!room.isSpace &&
        (room.isDirectChat || room.client.mergedWith(room.id).isNotEmpty))
      _item(
        ChatContextAction.editMerged,
        Icons.contact_page_outlined,
        'Edit contact…',
      ),
    _item(
      ChatContextAction.notificationsMenu,
      room.pushRuleState != PushRuleState.notify
          ? Icons.notifications_off_outlined
          : room.alwaysNotify
          ? Icons.notifications_active
          : Icons.notifications_outlined,
      l10n.notifications,
      submenu: true,
    ),
    _item(
      ChatContextAction.remindMenu,
      Icons.alarm_outlined,
      'Remind or snooze',
      submenu: true,
    ),
    _item(
      ChatContextAction.organizeMenu,
      Icons.label_outlined,
      'Organize',
      submenu: true,
    ),
    _item(
      ChatContextAction.removeMenu,
      Icons.block_outlined,
      'Block or leave',
      submenu: true,
    ),
  ];
}

/// The items of [menu], or null when it isn't a submenu.
List<PopupMenuEntry<ChatContextAction>>? chatSubmenuItems(
  BuildContext context,
  Room room,
  ChatContextAction menu, {
  String? activeTag,
}) {
  final l10n = L10n.of(context);
  final red = Theme.of(context).colorScheme.onErrorContainer;
  final muted = room.pushRuleState != PushRuleState.notify;
  final time = DateFormat('E h:mm a');
  return switch (menu) {
    ChatContextAction.notificationsMenu => [
      _item(
        ChatContextAction.mute,
        muted ? Icons.notifications_off : Icons.notifications_off_outlined,
        muted ? l10n.unmuteChat : l10n.muteChat,
      ),
      // A muted chat stays muted, so only offer this for others.
      if (!muted || room.alwaysNotify)
        _item(
          ChatContextAction.alwaysNotify,
          room.alwaysNotify
              ? Icons.notifications_active
              : Icons.notifications_active_outlined,
          room.alwaysNotify ? 'Stop always notifying' : 'Always notify',
        ),
      if (PlatformInfos.isAndroid || PlatformInfos.isWindows)
        _item(
          ChatContextAction.notificationSound,
          Icons.music_note_outlined,
          'Notification sound…',
        ),
      if (PlatformInfos.isAndroid)
        _item(
          ChatContextAction.autoRead,
          ReadAloud.isAutoReadChat(room)
              ? Icons.voice_over_off_outlined
              : Icons.record_voice_over_outlined,
          ReadAloud.isAutoReadChat(room)
              ? 'Stop auto-reading this chat'
              : 'Auto-read this chat aloud',
        ),
    ],
    ChatContextAction.remindMenu => [
      _item(
        ChatContextAction.remind,
        Icons.alarm_outlined,
        room.remindAt == null
            ? 'Remind me…'
            : 'Cancel reminder (${time.format(room.remindAt!)})',
      ),
      _item(
        ChatContextAction.snooze,
        Icons.snooze_outlined,
        room.snoozeUntil == null
            ? 'Snooze…'
            : 'Unsnooze (was until ${time.format(room.snoozeUntil!)})',
      ),
    ],
    ChatContextAction.organizeMenu => [
      _item(ChatContextAction.addTag, Icons.bookmark_add_outlined, l10n.addTag),
      if (activeTag != null || userTagsOf(room).isNotEmpty)
        _item(
          ChatContextAction.removeTag,
          Icons.bookmark_remove_outlined,
          l10n.removeTag,
        ),
      if (!room.isFavourite)
        _item(
          ChatContextAction.lowPriority,
          room.isLowPriority ? Icons.low_priority : Icons.low_priority_outlined,
          room.isLowPriority ? l10n.unsetLowPriority : l10n.setLowPriority,
        ),
      if (room.client.rooms.any(
        (space) =>
            space.isSpace &&
            space.canChangeStateEvent(EventTypes.SpaceChild) &&
            !space.spaceChildren.any((c) => c.roomId == room.id),
      ))
        _item(
          ChatContextAction.addToSpace,
          Icons.group_work_outlined,
          l10n.addToSpace,
        ),
      if (!room.isSpace) ...[
        _item(ChatContextAction.merge, Icons.merge_outlined, 'Merge with…'),
        _item(
          ChatContextAction.chooseImage,
          Icons.image_outlined,
          'Choose image…',
        ),
        if (room.customAvatar != null)
          _item(
            ChatContextAction.resetImage,
            Icons.hide_image_outlined,
            'Reset image',
          ),
      ],
    ],
    ChatContextAction.removeMenu => [
      for (final (action, icon, label) in blockChoices(context, room))
        _item(action, icon, label),
      if (room.canDeleteChatOnNetwork)
        _item(
          ChatContextAction.deleteOnNetwork,
          Icons.delete_forever_outlined,
          'Delete on ${networkName(room)}',
        ),
      _item(
        ChatContextAction.leave,
        Icons.delete_outlined,
        l10n.leave,
        color: red,
      ),
    ],
    _ => null,
  };
}

/// Block or unblock, on the network where its bridge can, also used inside
/// the chat list's folders.
List<(ChatContextAction, IconData, String)> blockChoices(
  BuildContext context,
  Room room,
) {
  final l10n = L10n.of(context);
  if (!room.canBlockUser) {
    return [
      room.isBlocked
          ? (
              ChatContextAction.blockChat,
              Icons.check_circle_outline,
              l10n.unblock,
            )
          : (ChatContextAction.blockChat, Icons.block_outlined, l10n.block),
    ];
  }
  if (room.blockedHere) {
    return [
      (
        ChatContextAction.networkUnblock,
        Icons.check_circle_outline,
        l10n.unblock,
      ),
    ];
  }
  return [
    (ChatContextAction.networkBlock, Icons.block_outlined, l10n.block),
    if (room.canReportSpam)
      (
        ChatContextAction.networkBlockReport,
        Icons.report_outlined,
        'Block & report spam',
      ),
  ];
}

/// Opens the submenu when [picked] is one; otherwise returns [picked].
Future<ChatContextAction?> openChatSubmenu(
  BuildContext context,
  Room room,
  ChatContextAction picked,
  RelativeRect position, {
  String? activeTag,
}) async {
  if (picked == ChatContextAction.removeMenu) {
    await room.postLoad(); // which actions the bridge offers
    if (!context.mounted) return null;
  }
  final items = chatSubmenuItems(context, room, picked, activeTag: activeTag);
  if (items == null) return picked;
  return showMenu(context: context, position: position, items: items);
}

/// Does [action] on [room]. [onGone] runs when the chat left the list
/// (archived, blocked, deleted…), so its page can close.
Future<void> performChatAction(
  BuildContext context,
  Room room,
  ChatContextAction action, {
  String? activeTag,
  required VoidCallback onGone,
}) async {
  // A merged contact is one row; actions apply to every room in it, or a
  // sibling network's room just takes the row's place.
  final group = [room, ...room.client.mergedWith(room.id)];
  Future<void> forAll(Future<void> Function(Room r) f) =>
      Future.wait(group.map(f));

  switch (action) {
    case ChatContextAction.favorite:
      await showFutureLoadingDialog(
        context: context,
        future: () => forAll((r) => r.setFavourite(!room.isFavourite)),
      );
      return;
    case ChatContextAction.alwaysNotify:
      final on = !room.alwaysNotify;
      final result = await showFutureLoadingDialog(
        context: context,
        future: () => room.setAlwaysNotify(on),
      );
      if (result.error != null || !on || !PlatformInfos.isAndroid) return;
      if (await NetworkSounds.hasDndAccess() || !context.mounted) return;
      final open = await showOkCancelAlertDialog(
        context: context,
        title: 'Get through Do Not Disturb?',
        message:
            'Android needs your permission once: turn on LegacyChat on the '
            'page that opens. Without it, this chat still gets through '
            'LegacyChat\'s own quiet hours.',
        okLabel: 'Open settings',
        cancelLabel: 'Not now',
      );
      if (open == OkCancelResult.ok) await NetworkSounds.openDndAccess();
      return;
    case ChatContextAction.notificationSound:
      if (PlatformInfos.isAndroid) {
        return NetworkSounds.openAndroidChatChannel(room);
      }
      final now = NetworkSounds.windowsChatSoundOf(room);
      final sound = await showModalActionPopup(
        context: context,
        title: 'Notification sound',
        actions: [
          for (final e in NetworkSounds.windowsChoices.entries)
            AdaptiveModalAction(
              value: e.key,
              label: e.key == 'default' ? 'Same as its network' : e.value,
              icon: e.key == now ? const Icon(Icons.check) : null,
            ),
        ],
      );
      if (sound == null) return;
      for (final r in group) {
        await NetworkSounds.setWindowsSound(r.id, sound);
      }
      return;
    case ChatContextAction.autoRead:
      await ReadAloud.setAutoRead(group, !ReadAloud.isAutoReadChat(room));
      return;
    case ChatContextAction.readAloud:
      await ReadAloud.readUnread(context, group);
      return;
    case ChatContextAction.markUnread:
      await showFutureLoadingDialog(
        context: context,
        future: () => forAll((r) => r.markUnread(!room.markedUnread)),
      );
      return;
    case ChatContextAction.mute:
      await showFutureLoadingDialog(
        context: context,
        future: () => forAll(
          (r) => r.setPushRuleState(
            room.pushRuleState == PushRuleState.notify
                ? PushRuleState.mentionsOnly
                : PushRuleState.notify,
          ),
        ),
      );
      return;
    case ChatContextAction.block:
      final inviteEvent = await room.requestUser(room.client.userID!);
      if (!context.mounted) return;
      context.go(
        '/rooms/settings/security/ignorelist',
        extra: inviteEvent?.senderId,
      );
    case ChatContextAction.archive:
      final result = await showFutureLoadingDialog(
        context: context,
        future: () => forAll((r) => r.setInboxArchived(!room.isInboxArchived)),
      );
      if (result.error == null) onGone();
      return;
    case ChatContextAction.snooze:
      DateTime? until;
      if (room.snoozeUntil == null) {
        until = await showSendLaterDialog(
          context,
          title: 'Snooze until',
          icon: Icons.snooze_outlined,
          note: 'Archived until then, then back as unread.',
        );
        if (until == null || !context.mounted) return;
      }
      final result = await showFutureLoadingDialog(
        context: context,
        future: () => forAll(
          (r) => r.setInboxArchived(until != null, snoozeUntil: until),
        ),
      );
      if (result.error == null && until != null) onGone();
      return;
    case ChatContextAction.remind:
      DateTime? at;
      if (room.remindAt == null) {
        at = await showSendLaterDialog(
          context,
          title: 'Remind me',
          icon: Icons.alarm_outlined,
          note: 'The chat stays where it is; you get a notification.',
        );
        if (at == null || !context.mounted) return;
      }
      await showFutureLoadingDialog(
        context: context,
        future: () => room.setReminder(at),
      );
      return;
    case ChatContextAction.networkBlock:
    case ChatContextAction.networkBlockReport:
    case ChatContextAction.networkUnblock:
      final block = action != ChatContextAction.networkUnblock;
      final done = await confirmNetworkBlock(
        context,
        room,
        block: block,
        report: action == ChatContextAction.networkBlockReport,
      );
      if (done && block) onGone();
      return;
    case ChatContextAction.deleteOnNetwork:
      if (await confirmDeleteOnNetwork(context, room)) onGone();
      return;
    case ChatContextAction.blockChat:
      final result = await showFutureLoadingDialog(
        context: context,
        future: () => forAll((r) => r.setBlocked(!room.isBlocked)),
      );
      if (result.error == null) onGone();
      return;
    case ChatContextAction.leave:
      final confirmed = await showOkCancelAlertDialog(
        context: context,
        title: L10n.of(context).areYouSure,
        message: L10n.of(context).archiveRoomDescription,
        okLabel: L10n.of(context).leave,
        cancelLabel: L10n.of(context).cancel,
        isDestructive: true,
      );
      if (confirmed == OkCancelResult.cancel) return;
      if (!context.mounted) return;

      final result = await showFutureLoadingDialog(
        context: context,
        future: room.leave,
      );
      if (result.error == null) onGone();
      return;
    case ChatContextAction.addToSpace:
      final spacesWithPowerLevels = room.client.rooms.where(
        (space) =>
            space.isSpace &&
            space.canChangeStateEvent(EventTypes.SpaceChild) &&
            !space.spaceChildren.any((c) => c.roomId == room.id),
      );
      final space = await showModalActionPopup(
        context: context,
        title: L10n.of(context).space,
        actions: spacesWithPowerLevels
            .map(
              (space) => AdaptiveModalAction(
                value: space,
                label: space.getLocalizedDisplayname(
                  MatrixLocals(L10n.of(context)),
                ),
              ),
            )
            .toList(),
      );
      if (space == null) return;
      if (!context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => space.setSpaceChild(room.id),
      );
    case ChatContextAction.lowPriority:
      await showFutureLoadingDialog(
        context: context,
        future: () => room.setLowPriority(!room.isLowPriority),
      );
      return;
    case ChatContextAction.addTag:
      final existingTags = {
        for (final r in room.client.rooms) ...userTagsOf(r),
      }.difference(userTagsOf(room)).toList();
      String? tag;
      if (existingTags.isNotEmpty) {
        tag = await showModalActionPopup<String?>(
          context: context,
          actions: [
            ...existingTags.map((tag) {
              final displayTag = tag.replaceFirst('u.', '');
              return AdaptiveModalAction(label: displayTag, value: displayTag);
            }),
            AdaptiveModalAction(
              label: L10n.of(context).createNewTag,
              value: null,
            ),
          ],
        );
        if (!context.mounted) return;
      }
      tag ??= await showTextInputDialog(
        context: context,
        title: L10n.of(context).addTag,
        hintText: L10n.of(context).tagName,
      );
      final newTag = tag;
      if (!context.mounted) return;
      if (newTag == null) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => room.addTag('u.$newTag'),
      );
      return;
    case ChatContextAction.removeTag:
      final tags = userTagsOf(room).toList();
      final tag =
          activeTag ??
          (tags.length == 1
              ? tags.single
              : await showModalActionPopup<String>(
                  context: context,
                  title: L10n.of(context).removeTag,
                  actions: [
                    for (final t in tags)
                      AdaptiveModalAction(
                        label: t.replaceFirst('u.', ''),
                        value: t,
                      ),
                  ],
                ));
      if (tag == null || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => room.removeTag(tag),
      );
      return;
    case ChatContextAction.merge:
      final others = await showMergeContactsDialog(context, room);
      if (others == null || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () => room.client.mergeRooms(room.id, others),
      );
      return;
    case ChatContextAction.chooseImage:
      // Merged contact: offer the merged chats' own pictures too.
      final withPictures = [
        room,
        ...room.client.mergedWith(room.id),
      ].where((r) => r.avatar != null).toList();
      if (room.client.mergedWith(room.id).isNotEmpty &&
          withPictures.isNotEmpty) {
        final l10n = MatrixLocals(L10n.of(context));
        // Room id of the picture to use; '' means pick a file.
        final source = await showModalActionPopup<String>(
          context: context,
          title: 'Choose image',
          actions: [
            for (final r in withPictures)
              AdaptiveModalAction(
                value: r.id,
                label:
                    '${r.getLocalizedDisplayname(l10n)} · '
                    '${r.bridgeProtocolName ?? 'Matrix'} picture',
              ),
            AdaptiveModalAction(value: '', label: 'From your computer…'),
          ],
        );
        if (source == null || !context.mounted) return;
        if (source.isNotEmpty) {
          final avatar = withPictures.firstWhere((r) => r.id == source).avatar;
          await showFutureLoadingDialog(
            context: context,
            future: () => room.setCustomAvatar(avatar),
          );
          return;
        }
      }
      final picked = (await selectFiles(
        context,
        type: FileType.image,
      )).firstOrNull;
      if (picked == null || !context.mounted) return;
      await showFutureLoadingDialog(
        context: context,
        future: () async {
          final mxc = await room.client.uploadContent(
            await picked.readAsBytes(),
            filename: picked.name,
            contentType: picked.mimeType,
          );
          await room.setCustomAvatar(mxc);
        },
      );
      return;
    case ChatContextAction.resetImage:
      await showFutureLoadingDialog(
        context: context,
        future: () => room.setCustomAvatar(null),
      );
      return;
    case ChatContextAction.editMerged:
      await showEditMergedContactDialog(context, room);
      return;
    case ChatContextAction.goToSpace:
    case ChatContextAction.notificationsMenu:
    case ChatContextAction.remindMenu:
    case ChatContextAction.organizeMenu:
    case ChatContextAction.removeMenu:
      throw ('Should not be handled!');
  }
}
