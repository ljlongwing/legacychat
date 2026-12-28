// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: one row standing for several chats: the "Security codes" folder
// (tag == null) or a tag the user folded. Tap for the list. The codes folder
// also has a copy button for the newest code.

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/utils/code_senders.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/folded_tags.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/chat_actions.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class FolderRow extends StatelessWidget {
  final List<Room> rooms; // newest first
  final String? tag; // null = the security codes folder
  final ChatListController controller;
  final bool shaded;

  const FolderRow({
    this.shaded = false,
    super.key,
    required this.rooms,
    required this.tag,
    required this.controller,
  });

  /// The "Unknown senders" folder; not a real tag.
  static const unknownTag = '\u0000unknown';

  /// The "Promotions" folder (short codes that don't send codes); not a real tag.
  static const promotionsTag = '\u0000promotions';

  bool get _codes => tag == null;
  bool get _unknown => tag == unknownTag;
  bool get _promo => tag == promotionsTag;
  String get _title => _unknown
      ? 'Unknown senders'
      : _promo
      ? 'Promotions'
      : tag?.replaceFirst('u.', '') ?? 'Security codes';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newest = rooms.first;
    final body = newest.lastEvent?.body ?? '';
    final code = _codes ? extractCode(body) : null;
    final unread = rooms.where((r) => r.isUnreadOrInvited).length;
    final weight = unread > 0 ? FontWeight.bold : FontWeight.normal;
    // Same size as chat pictures (34 × the profile picture size setting).
    final avatarSize = (34 * AppSettings.avatarSizeFactor.value)
        .roundToDouble();
    // Swipe left for Archive, like a chat row.
    return Slidable(
      key: ValueKey('swipe_folder_$tag'),
      groupTag: 'chat_list',
      endActionPane: ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.25,
        children: [
          SlidableAction(
            onPressed: (_) => _archiveAll(context),
            icon: Icons.archive_outlined,
            label: 'Archive',
            backgroundColor: Colors.teal.shade700,
            foregroundColor: theme.colorScheme.onPrimary,
          ),
        ],
      ),
      // Padding, shape and density as ChatListItem, so the row is no taller.
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Material(
          borderRadius: BorderRadius.circular(AppConfig.borderRadius),
          clipBehavior: Clip.hardEdge,
          color: shaded ? theme.colorScheme.surfaceContainerHigh : null,
          child: GestureDetector(
            onSecondaryTap: () => _folderMenu(context),
            child: _tile(
              context,
              theme,
              avatarSize,
              body,
              code,
              unread,
              weight,
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    ThemeData theme,
    double avatarSize,
    String body,
    String? code,
    int unread,
    FontWeight weight,
  ) {
    final newest = rooms.first;
    return ListTile(
      minVerticalPadding: 5,
      minTileHeight: avatarSize + 10,
      titleAlignment: ListTileTitleAlignment.center,
      dense: true,
      visualDensity: const VisualDensity(vertical: -4),
      horizontalTitleGap: 10,
      minLeadingWidth: avatarSize,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      leading: CircleAvatar(
        radius: avatarSize / 2,
        backgroundColor: theme.colorScheme.tertiaryContainer,
        foregroundColor: theme.colorScheme.onTertiaryContainer,
        child: Icon(
          _codes
              ? Icons.password_outlined
              : _unknown
              ? Icons.person_search_outlined
              : _promo
              ? Icons.local_offer_outlined
              : Icons.folder_outlined,
        ),
      ),
      title: Text(
        '$_title (${rooms.length})',
        maxLines: 1,
        style: TextStyle(fontSize: 14, fontWeight: weight),
      ),
      subtitle: Text(
        '${newest.getLocalizedDisplayname()}: $body',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 13, fontWeight: weight),
      ),
      trailing: Row(
        mainAxisSize: .min,
        children: [
          Text(
            newest.latestEventReceivedTime.localizedTimeShort(context),
            style: TextStyle(fontSize: 12, fontWeight: weight),
          ),
          if (unread > 0) ...[
            const SizedBox(width: 8),
            Badge(label: Text('$unread')),
          ],
          if (code != null) _CopyButton(code),
        ],
      ),
      onTap: () => _showList(context),
      onLongPress: () => _folderMenu(context),
    );
  }

  Future<void> _folderMenu(BuildContext context) async {
    final action = await showModalActionPopup<String>(
      context: context,
      title: _title,
      cancelLabel: 'Cancel',
      actions: [
        AdaptiveModalAction(
          label: 'Archive all ${rooms.length} chats',
          value: 'archive',
        ),
        if (!_codes && !_unknown && !_promo)
          AdaptiveModalAction(
            label: 'Show these chats in All chats',
            value: 'unfold',
          ),
      ],
    );
    if (!context.mounted) return;
    if (action == 'archive') await _archiveAll(context);
    if (action == 'unfold') await rooms.first.client.setTagFolded(tag!, false);
  }

  /// Archives every chat in the folder (and the rest of any merged contact);
  /// a new message brings a chat back, as with any archived chat.
  Future<void> _archiveAll(BuildContext context) => showFutureLoadingDialog(
    context: context,
    future: () => Future.wait([
      for (final r in rooms)
        ...[
          r,
          ...r.client.mergedWith(r.id),
        ].map((r) => r.setInboxArchived(true)),
    ]),
  );

  void _showList(BuildContext context) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      // The sheet keeps its own copy so a chat archived or moved out leaves
      // it at once; the folder row catches up from sync.
      builder: (sheet, scroll) => StatefulBuilder(
        builder: (sheet, setSheet) => ListView(
          controller: scroll,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            for (final r in rooms.where((r) => !_gone.contains(r.id)))
              Row(
                children: [
                  Expanded(
                    child: ChatListItem(
                      r,
                      onTap: () {
                        Navigator.of(sheet).pop();
                        controller.onChatTap(r);
                      },
                      onLongPress: (c) => _codes || _unknown || _promo
                          ? _itemMenu(c, sheet, r, setSheet)
                          : controller.chatContextAction(r, c),
                    ),
                  ),
                  if (_codes)
                    if (extractCode(r.lastEvent?.body ?? '') case final c?)
                      _CopyButton(c),
                  const SizedBox(width: 8),
                ],
              ),
          ],
        ),
      ),
    ),
  ).whenComplete(_gone.clear);

  /// Chats taken out while the sheet is open (it lists a fixed snapshot).
  static final _gone = <String>{};

  /// Long-press on a chat inside the codes or unknown senders folder.
  Future<void> _itemMenu(
    BuildContext context,
    BuildContext sheet,
    Room room,
    StateSetter setSheet,
  ) async {
    void takeOut() {
      if (!sheet.mounted) return;
      _gone.add(room.id);
      if (rooms.every((r) => _gone.contains(r.id))) {
        Navigator.of(sheet).pop();
      } else {
        setSheet(() {});
      }
    }

    await room.postLoad(); // which actions the bridge offers
    if (!context.mounted) return;
    final action = await showModalActionPopup<Object>(
      context: context,
      title: room.getLocalizedDisplayname(),
      cancelLabel: 'Cancel',
      actions: [
        AdaptiveModalAction(label: 'Archive', value: 'archive'),
        AdaptiveModalAction(
          label: _codes
              ? 'Not a code sender (show in the main list)'
              : _promo
              ? 'Not a promotion (show in the main list)'
              : 'Known (show in the main list)',
          value: 'out',
        ),
        for (final (action, _, label) in blockChoices(context, room))
          AdaptiveModalAction(label: label, value: action, isDestructive: true),
      ],
    );
    if (action == null || !context.mounted) return;
    if (action is ChatContextAction) {
      await controller.runChatAction(room, action, null, takeOut);
      return;
    }
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => action == 'archive'
          ? Future.wait(
              [
                room,
                ...room.client.mergedWith(room.id),
              ].map((r) => r.setInboxArchived(true)),
            )
          : _codes
          ? room.setNotCodeSender()
          : _promo
          ? room.setNotPromotionSender()
          : room.setKnownSender(),
    );
    if (result.error != null) return;
    takeOut();
    controller.redraw();
  }
}

class _CopyButton extends StatelessWidget {
  final String code;
  const _CopyButton(this.code);

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy $code',
    icon: const Icon(Icons.copy_outlined, size: 20),
    onPressed: () {
      Clipboard.setData(ClipboardData(text: code));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Copied $code')));
    },
  );
}
