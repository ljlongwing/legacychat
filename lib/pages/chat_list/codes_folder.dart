// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: one "Security codes" row for all verification-code senders. Tap
// for the list; the copy button copies the newest code.

import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/utils/code_senders.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class CodesFolderRow extends StatelessWidget {
  final List<Room> rooms; // newest first
  final ChatListController controller;

  const CodesFolderRow({
    super.key,
    required this.rooms,
    required this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final newest = rooms.first;
    final body = newest.lastEvent?.body ?? '';
    final code = extractCode(body);
    final unread = rooms.any((r) => r.isUnreadOrInvited);
    final weight = unread ? FontWeight.bold : FontWeight.normal;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: CircleAvatar(
        backgroundColor: theme.colorScheme.tertiaryContainer,
        foregroundColor: theme.colorScheme.onTertiaryContainer,
        child: const Icon(Icons.password_outlined),
      ),
      title: Text(
        'Security codes (${rooms.length})',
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
          if (code != null) _CopyButton(code),
        ],
      ),
      onTap: () => _showList(context),
    );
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
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Security codes',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                    onLongPress: (c) => _notACodeSender(c, sheet, r),
                  ),
                ),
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
