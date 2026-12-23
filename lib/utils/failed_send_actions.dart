// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: what to do about a message the network didn't take ("Not sent").

/// The same person's chats on other networks that can take a message.
List<Room> otherNetworksOf(Room room) => [
  for (final r in room.client.mergedWith(room.id))
    if (r.canSendDefaultMessages) r,
];

/// [event]'s content for another chat: a reply or thread there would point at
/// a message that chat doesn't have.
Map<String, Object?> contentForOtherChat(Event event) =>
    Map<String, Object?>.from(event.content)..remove('m.relates_to');

/// Sends it again, asking first when the first copy [mayStillGoOut].
Future<void> retryFailedSend(
  BuildContext context,
  Event event, {
  required bool mayStillGoOut,
}) async {
  if (mayStillGoOut) {
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: 'Send it again?',
      message:
          "Your phone never said whether the first one went out. If it's sent "
          'later, they get this message twice.',
      okLabel: 'Send again',
      cancelLabel: 'Cancel',
    );
    if (answer != OkCancelResult.ok || !context.mounted) return;
  }
  await showFutureLoadingDialog(
    context: context,
    future: () => retryBridgeSend(event),
  );
}

/// Sends it to the same person on another of their networks.
Future<void> sendOnOtherNetwork(
  BuildContext context,
  Event event,
  List<Room> others,
) async {
  final to = others.length == 1
      ? others.single
      : await showModalActionPopup<Room>(
          context: context,
          title: 'Send on',
          cancelLabel: 'Cancel',
          actions: [
            for (final r in others)
              AdaptiveModalAction(
                label: r.bridgeProtocolName ?? r.getLocalizedDisplayname(),
                value: r,
              ),
          ],
        );
  if (to == null || !context.mounted) return;
  await showFutureLoadingDialog(
    context: context,
    future: () => to.sendEvent(contentForOtherChat(event)),
  );
}
