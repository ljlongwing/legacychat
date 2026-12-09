// LJ fork: back button that, while the chat list is hidden, shows a red dot
// for connection trouble (sync error or a bridge logged out) or else the
// unread count of the other chats.

import 'package:badges/badges.dart' as b;
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/unread_rooms_badge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// mautrix bridges attach `fi.mau.bridge_state` to their status notices in
/// the bridge bot's management room; CONNECTED follows an error once fixed.
bool isBridgeErrorContent(Map<String, Object?> content) {
  final state = content['fi.mau.bridge_state'];
  if (state is! Map) return false;
  return !const {
    'CONNECTED',
    'CONNECTING',
    'BACKFILLING',
    'STARTING',
  }.contains(state['state_event']);
}

// shortcut: looks only at each room's last event, so typing in a bridge bot
// room after an error hides it; track states per login if that bites.
bool hasBridgeError(Client client) => client.rooms.any(
  (r) => r.lastEvent != null && isBridgeErrorContent(r.lastEvent!.content),
);

class ChatBackButton extends StatelessWidget {
  final String roomId;
  const ChatBackButton({required this.roomId, super.key});

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final theme = Theme.of(context);
    return StreamBuilder(
      // Fires on every sync attempt, including failed ones.
      stream: client.onSyncStatus.stream,
      builder: (context, _) {
        final problem =
            client.onSyncStatus.value?.status == SyncStatus.error ||
            hasBridgeError(client);
        final count = problem
            ? 0
            : unreadMessageCount(
                client.rooms.where(
                  (r) => r.id != roomId && !r.isHiddenFromInbox && !r.isSpace,
                ),
              );
        return b.Badge(
          showBadge: problem || count > 0,
          position: b.BadgePosition.topEnd(top: 2, end: 2),
          badgeAnimation: const b.BadgeAnimation.scale(),
          badgeStyle: b.BadgeStyle(
            badgeColor: problem
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
            padding: EdgeInsets.all(problem ? 5 : 4),
            borderSide: BorderSide(color: theme.colorScheme.surface, width: 2),
          ),
          badgeContent: problem
              ? null
              : Text(
                  count.toString(),
                  style: TextStyle(
                    color: theme.colorScheme.onPrimary,
                    fontSize: 10,
                  ),
                ),
          child: const BackButton(),
        );
      },
    );
  }
}
