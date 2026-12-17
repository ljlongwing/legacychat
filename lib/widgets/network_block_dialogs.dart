// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: confirm-then-run for the bridge's block / report spam / delete
// actions, shared by the chat menu and the chat list's context menu.

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

String networkName(Room room) => room.bridgeProtocolName ?? 'the network';

Future<void> confirmNetworkBlock(
  BuildContext context,
  Room room, {
  required bool block,
  bool report = false,
}) async {
  final name = room.getLocalizedDisplayname();
  final network = networkName(room);
  final confirmed = await showOkCancelAlertDialog(
    context: context,
    title: block
        ? (report ? 'Block & report $name?' : 'Block $name?')
        : 'Unblock $name?',
    message: block
        ? 'They can no longer reach you on $network.'
              '${report ? ' $network is also told this is spam.' : ''}'
        : 'They can reach you on $network again.',
    okLabel: block ? (report ? 'Block & report' : 'Block') : 'Unblock',
    cancelLabel: L10n.of(context).cancel,
    isDestructive: block,
  );
  if (confirmed != OkCancelResult.ok || !context.mounted) return;
  final result = await showFutureLoadingDialog(
    context: context,
    future: () => room.setBlockedOnNetwork(block, reportSpam: report),
  );
  // Blocked chats leave the list; don't leave this one open.
  if (block && result.error == null && context.mounted) context.go('/rooms');
}

/// True once the conversation was deleted on the network.
Future<bool> confirmDeleteOnNetwork(BuildContext context, Room room) async {
  final network = networkName(room);
  final confirmed = await showOkCancelAlertDialog(
    context: context,
    title: 'Delete on $network?',
    message:
        'This deletes the whole conversation on $network too, not just '
        'here. It can\'t be undone.',
    okLabel: L10n.of(context).delete,
    cancelLabel: L10n.of(context).cancel,
    isDestructive: true,
  );
  if (confirmed != OkCancelResult.ok || !context.mounted) return false;
  final result = await showFutureLoadingDialog(
    context: context,
    future: room.deleteChatOnNetwork,
  );
  return result.error == null;
}
