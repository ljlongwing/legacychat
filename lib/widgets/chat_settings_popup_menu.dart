// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/hidden_messages.dart';
import 'package:fluffychat/utils/pop_out_window.dart'
    if (dart.library.js_interop) 'package:fluffychat/utils/web_stubs.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'matrix.dart';
import 'network_block_dialogs.dart';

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
  contactCard,
  catchUp,
  popOut,
}

class ChatSettingsPopupMenu extends StatefulWidget {
  final Room room;
  final bool displayChatDetails;
  final VoidCallback? onReadUnreadAloud;

  /// LJ fork: opens Edit contact (name, add/remove chats).
  final VoidCallback? onContactCard;

  /// LJ fork: AI summary of the unread (or recent) messages.
  final VoidCallback? onCatchUp;

  /// LJ fork: Windows: small always-on-top window with just this chat.
  final VoidCallback? onPopOut;

  const ChatSettingsPopupMenu(
    this.room,
    this.displayChatDetails, {
    this.onReadUnreadAloud,
    this.onCatchUp,
    this.onPopOut,
    this.onContactCard,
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
              case ChatPopupMenuActions.contactCard:
                widget.onContactCard?.call();
                break;
              case ChatPopupMenuActions.catchUp:
                widget.onCatchUp?.call();
                break;
              case ChatPopupMenuActions.popOut:
                widget.onPopOut?.call();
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
            if (widget.onPopOut != null)
              _item(
                ChatPopupMenuActions.popOut,
                poppedOut.value
                    ? Icons.open_in_full_outlined
                    : Icons.picture_in_picture_alt_outlined,
                poppedOut.value ? 'Back to full size' : 'Pop out',
              ),
            if (widget.onCatchUp != null)
              _item(
                ChatPopupMenuActions.catchUp,
                Icons.auto_awesome_outlined,
                'Catch me up',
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
            if (widget.onContactCard != null)
              _item(
                ChatPopupMenuActions.contactCard,
                Icons.contacts_outlined,
                'Edit contact…',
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

  String get _network => networkName(widget.room);

  PopupMenuItem<ChatPopupMenuActions> _item(
    ChatPopupMenuActions value,
    IconData icon,
    String label,
  ) => PopupMenuItem<ChatPopupMenuActions>(
    value: value,
    child: Row(children: [Icon(icon), const SizedBox(width: 12), Text(label)]),
  );

  Future<void> _block(ChatPopupMenuActions choice) async {
    await confirmNetworkBlock(
      context,
      widget.room,
      block: choice != ChatPopupMenuActions.unblock,
      report: choice == ChatPopupMenuActions.blockAndReport,
    );
    if (mounted) setState(() {});
  }

  Future<void> _deleteOnNetwork() async {
    final router = GoRouter.of(context);
    if (await confirmDeleteOnNetwork(context, widget.room)) router.go('/rooms');
  }

  void _showChatDetails() {
    if (GoRouterState.of(context).uri.path.endsWith('/details')) {
      context.go('/rooms/${widget.room.id}');
    } else {
      context.go('/rooms/${widget.room.id}/details');
    }
  }
}
