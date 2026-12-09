// LJ fork: badge for buttons that lead to hidden chats (chat back arrow,
// chat list's rail button): a red dot for connection trouble (sync error or
// a bridge logged out), else the unread count of the inbox chats.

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
Iterable<Room> bridgeErrorRooms(Client client) => client.rooms.where(
  (r) => r.lastEvent != null && isBridgeErrorContent(r.lastEvent!.content),
);

class StatusBadge extends StatelessWidget {
  final Widget child;

  /// The open chat, left out of the count.
  final String? excludeRoomId;

  /// Defaults to a bare 24 px icon's corner; a 48 px button needs it inset.
  final b.BadgePosition? position;

  /// False shows [child] alone, e.g. while the rail shows the same info.
  final bool enabled;
  const StatusBadge({
    required this.child,
    this.enabled = true,
    this.excludeRoomId,
    this.position,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final client = Matrix.of(context).client;
    final theme = Theme.of(context);
    return StreamBuilder(
      // Fires on every sync attempt, including failed ones.
      stream: client.onSyncStatus.stream,
      builder: (context, _) {
        final syncError = client.onSyncStatus.value?.status == SyncStatus.error;
        final bridgeRooms = bridgeErrorRooms(client).toList();
        final problem = syncError || bridgeRooms.isNotEmpty;
        final count = problem
            ? 0
            : unreadMessageCount(
                client.rooms.where(
                  (r) =>
                      r.id != excludeRoomId &&
                      !r.isHiddenFromInbox &&
                      !r.isSpace,
                ),
              );
        return b.Badge(
          showBadge: problem || count > 0,
          position: position ?? b.BadgePosition.topEnd(top: -6, end: -8),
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
          child: problem
              ? Tooltip(
                  message: [
                    if (syncError) "Can't reach the server",
                    for (final r in bridgeRooms)
                      '${r.getLocalizedDisplayname()}: ${(r.lastEvent!.content['fi.mau.bridge_state'] as Map)['state_event']}',
                  ].join('\n'),
                  child: child,
                )
              : child,
        );
      },
    );
  }
}
