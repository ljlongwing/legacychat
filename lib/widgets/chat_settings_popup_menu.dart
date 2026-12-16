// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/hidden_messages.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'matrix.dart';

enum ChatPopupMenuActions {
  details,
  encryption,
  leave,
  search,
  readAloud,
  showHidden,
  block,
  blockAndReport,
  unblock,
  deleteOnNetwork,
}

class ChatSettingsPopupMenu extends StatefulWidget {
  final Room room;
  final bool displayChatDetails;
  final VoidCallback? onReadUnreadAloud;

  const ChatSettingsPopupMenu(
    this.room,
    this.displayChatDetails, {
    this.onReadUnreadAloud,
    super.key,
  });

  @override
  ChatSettingsPopupMenuState createState() => ChatSettingsPopupMenuState();
}

class ChatSettingsPopupMenuState extends State<ChatSettingsPopupMenu> {
  StreamSubscription? notificationChangeSub;

  @override
  void dispose() {
    notificationChangeSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    notificationChangeSub ??= Matrix.of(context).client.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.accountData?.any(
                (accountData) => accountData.type == 'm.push_rules',
              ) ??
              false,
        )
        .listen((u) => setState(() {}));
    return Stack(
      alignment: Alignment.center,
      children: [
        const SizedBox.shrink(),
        PopupMenuButton<ChatPopupMenuActions>(
          useRootNavigator: true,
          onSelected: (choice) async {
            switch (choice) {
              case ChatPopupMenuActions.leave:
                final l10n = L10n.of(context);
                final router = GoRouter.of(context);
                final confirmed = await showOkCancelAlertDialog(
                  context: context,
                  title: l10n.areYouSure,
                  message: l10n.archiveRoomDescription,
                  okLabel: l10n.leave,
                  cancelLabel: l10n.cancel,
                  isDestructive: true,
                );
                if (confirmed != OkCancelResult.ok) return;
                if (!context.mounted) return;
                final result = await showFutureLoadingDialog(
                  context: context,
                  future: () => widget.room.leave(),
                );
                if (result.error == null) {
                  router.go('/rooms');
                }

                break;
              case ChatPopupMenuActions.details:
                _showChatDetails();
                break;
              case ChatPopupMenuActions.search:
                context.go('/rooms/${widget.room.id}/search');
                break;
              case ChatPopupMenuActions.readAloud:
                widget.onReadUnreadAloud?.call();
                break;
              case ChatPopupMenuActions.showHidden:
                await showFutureLoadingDialog(
                  context: context,
                  future: () => widget.room.setHiddenForMe({}),
                );
                break;
              case ChatPopupMenuActions.encryption:
                context.go('/rooms/${widget.room.id}/encryption');
                break;
              case ChatPopupMenuActions.block:
              case ChatPopupMenuActions.blockAndReport:
              case ChatPopupMenuActions.unblock:
                await _block(choice);
                break;
              case ChatPopupMenuActions.deleteOnNetwork:
                await _deleteOnNetwork();
                break;
            }
          },
          itemBuilder: (BuildContext context) => [
            if (widget.room.hiddenForMe.isNotEmpty)
              PopupMenuItem<ChatPopupMenuActions>(
                value: ChatPopupMenuActions.showHidden,
                child: Row(
                  children: [
                    const Icon(Icons.visibility_outlined),
                    const SizedBox(width: 12),
                    Text(
                      'Show ${widget.room.hiddenForMe.length} hidden '
                      '${widget.room.hiddenForMe.length == 1 ? 'message' : 'messages'}',
                    ),
                  ],
                ),
              ),
            if (widget.onReadUnreadAloud != null)
              const PopupMenuItem<ChatPopupMenuActions>(
                value: ChatPopupMenuActions.readAloud,
                child: Row(
                  children: [
                    Icon(Icons.volume_up_outlined),
                    SizedBox(width: 12),
                    Text('Read unread aloud'),
                  ],
                ),
              ),
            if (widget.displayChatDetails && widget.room.membership == .join)
              PopupMenuItem<ChatPopupMenuActions>(
                value: ChatPopupMenuActions.details,
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded),
                    const SizedBox(width: 12),
                    Text(L10n.of(context).chatDetails),
                  ],
                ),
              ),
            if (widget.room.membership case .join || .leave)
              PopupMenuItem<ChatPopupMenuActions>(
                value: ChatPopupMenuActions.search,
                child: Row(
                  children: [
                    const Icon(Icons.search_outlined),
                    const SizedBox(width: 12),
                    Text(L10n.of(context).search),
                  ],
                ),
              ),
            if (widget.room.membership case .join || .leave)
              PopupMenuItem<ChatPopupMenuActions>(
                value: ChatPopupMenuActions.encryption,
                child: Row(
                  children: [
                    const Icon(Icons.lock_outlined),
                    const SizedBox(width: 12),
                    Text(L10n.of(context).encryption),
                  ],
                ),
              ),
            if (widget.room.membership == .join &&
                widget.room.canBlockUser) ...[
              if (widget.room.blockedHere)
                _item(
                  ChatPopupMenuActions.unblock,
                  Icons.check_circle_outline,
                  'Unblock',
                )
              else ...[
                _item(ChatPopupMenuActions.block, Icons.block, 'Block'),
                if (widget.room.canReportSpam)
                  _item(
                    ChatPopupMenuActions.blockAndReport,
                    Icons.report_outlined,
                    'Block & report spam',
                  ),
              ],
            ],
            if (widget.room.membership == .join &&
                widget.room.canDeleteChatOnNetwork)
              _item(
                ChatPopupMenuActions.deleteOnNetwork,
                Icons.delete_forever_outlined,
                'Delete on $_network',
              ),
            PopupMenuItem<ChatPopupMenuActions>(
              value: ChatPopupMenuActions.leave,
              child: Row(
                children: [
                  const Icon(Icons.delete_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).leave),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  String get _network => widget.room.bridgeProtocolName ?? 'the network';

  PopupMenuItem<ChatPopupMenuActions> _item(
    ChatPopupMenuActions value,
    IconData icon,
    String label,
  ) => PopupMenuItem<ChatPopupMenuActions>(
    value: value,
    child: Row(children: [Icon(icon), const SizedBox(width: 12), Text(label)]),
  );

  Future<void> _block(ChatPopupMenuActions choice) async {
    final block = choice != ChatPopupMenuActions.unblock;
    final report = choice == ChatPopupMenuActions.blockAndReport;
    final name = widget.room.getLocalizedDisplayname();
    final confirmed = await showOkCancelAlertDialog(
      context: context,
      title: block
          ? (report ? 'Block & report $name?' : 'Block $name?')
          : 'Unblock $name?',
      message: block
          ? 'They can no longer reach you on $_network.'
                '${report ? ' $_network is also told this is spam.' : ''}'
          : 'They can reach you on $_network again.',
      okLabel: block ? (report ? 'Block & report' : 'Block') : 'Unblock',
      cancelLabel: L10n.of(context).cancel,
      isDestructive: block,
    );
    if (confirmed != OkCancelResult.ok || !mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => widget.room.setBlocked(block, reportSpam: report),
    );
    if (mounted) setState(() {});
  }

  Future<void> _deleteOnNetwork() async {
    final router = GoRouter.of(context);
    final confirmed = await showOkCancelAlertDialog(
      context: context,
      title: 'Delete on $_network?',
      message:
          'This deletes the whole conversation on $_network too, not just '
          'here. It can\'t be undone.',
      okLabel: L10n.of(context).delete,
      cancelLabel: L10n.of(context).cancel,
      isDestructive: true,
    );
    if (confirmed != OkCancelResult.ok || !mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: widget.room.deleteChatOnNetwork,
    );
    if (result.error == null) router.go('/rooms');
  }

  void _showChatDetails() {
    if (GoRouterState.of(context).uri.path.endsWith('/details')) {
      context.go('/rooms/${widget.room.id}');
    } else {
      context.go('/rooms/${widget.room.id}/details');
    }
  }
}
