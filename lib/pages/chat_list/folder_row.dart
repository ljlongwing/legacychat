// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: one row standing for several chats: the "Security codes" folder
// (tag == null) or a tag the user folded. Tap for the list. The codes folder
// also has a copy button for the newest code.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/utils/code_senders.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/folded_tags.dart';
import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:flutter/services.dart';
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

  bool get _codes => tag == null;
  bool get _unknown => tag == unknownTag;
  String get _title => _unknown
      ? 'Unknown senders'
      : tag?.replaceFirst('u.', '') ?? 'Security codes';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newest = rooms.first;
    final body = newest.lastEvent?.body ?? '';
    final code = _codes ? extractCode(body) : null;
    final unread = rooms.where((r) => r.isUnreadOrInvited).length;
    final weight = unread > 0 ? FontWeight.bold : FontWeight.normal;
    return ListTile(
      tileColor: shaded ? theme.colorScheme.surfaceContainerHigh : null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: CircleAvatar(
        // Same size as chat pictures (34 × the profile picture size setting).
        radius: 17 * AppSettings.avatarSizeFactor.value,
        backgroundColor: theme.colorScheme.tertiaryContainer,
        foregroundColor: theme.colorScheme.onTertiaryContainer,
        child: Icon(
          _codes
              ? Icons.password_outlined
              : _unknown
              ? Icons.person_search_outlined
              : Icons.folder_outlined,
        ),
      ),
      title: Text(
        '$_title (${rooms.length})',
        maxLines: 1,
        style: TextStyle(fontWeight: weight),
      ),
      subtitle: Text(
        '${newest.getLocalizedDisplayname()}: $body',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: weight),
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
      onLongPress: _codes || _unknown ? null : () => _unfold(context),
    );
  }

  Future<void> _unfold(BuildContext context) async {
    final action = await showModalActionPopup<String>(
      context: context,
      title: _title,
      cancelLabel: 'Cancel',
      actions: [
        AdaptiveModalAction(
          label: 'Show these chats in All chats',
          value: 'unfold',
        ),
      ],
    );
    if (action != 'unfold') return;
    await rooms.first.client.setTagFolded(tag!, false);
  }

  void _showList(BuildContext context) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      builder: (sheet, scroll) => ListView(
        controller: scroll,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              _title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          for (final r in rooms)
            Row(
              children: [
                Expanded(
                  child: ChatListItem(
                    r,
                    onTap: () {
                      Navigator.of(sheet).pop();
                      controller.onChatTap(r);
                    },
                    onLongPress: (c) => _codes
                        ? _notACodeSender(c, sheet, r)
                        : _unknown
                        ? _known(c, sheet, r)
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
  );

  Future<void> _notACodeSender(
    BuildContext context,
    BuildContext sheet,
    Room room,
  ) async {
    final action = await showModalActionPopup<String>(
      context: context,
      title: room.getLocalizedDisplayname(),
      cancelLabel: 'Cancel',
      actions: [
        AdaptiveModalAction(
          label: 'Not a code sender (show in the main list)',
          value: 'out',
        ),
      ],
    );
    if (action != 'out') return;
    await room.setNotCodeSender();
    if (sheet.mounted) Navigator.of(sheet).pop();
  }
}

Future<void> _known(BuildContext context, BuildContext sheet, Room room) async {
  final action = await showModalActionPopup<String>(
    context: context,
    title: room.getLocalizedDisplayname(),
    cancelLabel: 'Cancel',
    actions: [
      AdaptiveModalAction(label: 'Known (show in the main list)', value: 'out'),
    ],
  );
  if (action != 'out') return;
  await room.setKnownSender();
  if (sheet.mounted) Navigator.of(sheet).pop();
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
