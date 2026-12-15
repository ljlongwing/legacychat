// LJ fork: badge for buttons that lead to hidden chats (chat back arrow,
// chat list's rail button): a red dot for connection trouble (sync error or
// a bridge logged out), else the unread count of the inbox chats.

import 'package:badges/badges.dart' as b;
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/unread_rooms_badge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Bridges whose login isn't working, as `"Network: STATE"`, from account
/// data a server job (dockervm /usr/local/bin/matrix_bridge_states.py) keeps
/// current from each bridge's provisioning API.
List<String> bridgeProblems(Map<String, Object?>? states) => [
  for (final st in (states ?? const {}).values)
    if (st is Map &&
        !const {
          'CONNECTED',
          'CONNECTING',
          'BACKFILLING',
          'STARTING',
        }.contains(st['state']))
      '${st['network']}: ${st['state']}',
];

/// Sidebar spaces and network names of bridges whose login isn't working,
/// so the red dot can also sit on that network's own sidebar icon.
({Set<String> spaces, Set<String> networks}) bridgeProblemTargets(
  Map<String, Object?>? states,
) {
  final spaces = <String>{}, networks = <String>{};
  for (final st in (states ?? const {}).values) {
    if (st is! Map || bridgeProblems({'x': st}).isEmpty) continue;
    if (st['network'] is String) networks.add(st['network'] as String);
    for (final s in (st['spaces'] as List? ?? const [])) {
      if (s is String) spaces.add(s);
    }
  }
  return (spaces: spaces, networks: networks);
}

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
        final bridges = bridgeProblems(
          client.accountData['tech.mylegacy.bridge_states']?.content,
        );
        final problem = syncError || bridges.isNotEmpty;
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
                    ...bridges,
                  ].join('\n'),
                  child: child,
                )
              : child,
        );
      },
    );
  }
}
