// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_app_bar_list_tile.dart';
import 'package:fluffychat/utils/chat_continuity.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: links to the chat this one carries on from, and the one it
/// carries on in (see chat_continuity.dart).
class ChatContinuityLinks extends StatelessWidget {
  final Room room;
  const ChatContinuityLinks(this.room, {super.key});

  /// The height the links take in [room], for the app bar to make room.
  static double heightFor(Room room) =>
      [room.continuesFrom, room.continuedIn].nonNulls.length *
      ChatAppBarListTile.fixedHeight;

  @override
  Widget build(BuildContext context) {
    String name(Room other) =>
        other.getLocalizedDisplayname(MatrixLocals(L10n.of(context)));
    Widget link(Room other, IconData icon, String title) => ChatAppBarListTile(
      leading: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Icon(icon, size: 18),
      ),
      title: title,
      trailing: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Icon(Icons.chevron_right_outlined, size: 18),
      ),
      onTap: () => context.go('/rooms/${other.id}'),
    );

    final from = room.continuesFrom, next = room.continuedIn;
    return Column(
      mainAxisSize: .min,
      children: [
        if (from != null)
          link(
            from,
            Icons.history_outlined,
            'Earlier messages are in ${name(from)}',
          ),
        if (next != null)
          link(next, Icons.forward_outlined, 'Carries on in ${name(next)}'),
      ],
    );
  }
}
