// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/navi_rail_item.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/stream_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/status_badge.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class SpacesNavigationRail extends StatelessWidget {
  final String? activeSpaceId;
  final void Function() onGoToChats;
  final void Function(String) onGoToSpaceId;
  final ActiveFilter activeFilter;
  final void Function(ActiveFilter) onGoToFilter;
  final Widget? footer;

  const SpacesNavigationRail({
    required this.activeSpaceId,
    required this.onGoToChats,
    required this.onGoToSpaceId,
    required this.activeFilter,
    required this.onGoToFilter,
    this.footer,
    super.key,
  });

  bool isChild(Room parent, Room child) =>
      parent.spaceChildren.any((spaceChild) => spaceChild.roomId == child.id);

  @override
  Widget build(BuildContext context) {
    final client = Matrix.of(context).client;
    final coloredMode = !FluffyThemes.isColumnMode(context);
    final theme = Theme.of(context);
    return Material(
      color: coloredMode ? theme.colorScheme.surfaceContainer : null,
      child: SafeArea(
        right: false,
        child: StreamBuilder(
          key: ValueKey(client.userID.toString()),
          stream: client.onSync.stream
              .where(
                (s) =>
                    s.hasRoomUpdate ||
                    (s.accountData?.any(
                          (a) => a.type == 'tech.mylegacy.bridge_states',
                        ) ??
                        false),
              )
              .rateLimit(const Duration(seconds: 1)),
          builder: (context, _) {
            final allSpaces = client.rooms
                .where((room) => room.isSpace && room.membership == .join)
                .toList();
            // shortcut: only handles direct cycles (A <-> B), longer cycles
            // still hide all spaces involved. Upgrade if this shows up.
            allSpaces.removeWhere(
              (space) => allSpaces.any(
                (parent) => isChild(parent, space) && !isChild(space, parent),
              ),
            );
            // LJ fork: red dot on the icon of a network that's signed out.
            final problems = bridgeProblemTargets(
              client.accountData['tech.mylegacy.bridge_states']?.content,
            );
            bool hasProblem(Room space) =>
                problems.spaces.contains(space.id) ||
                (problems.networks.isNotEmpty &&
                    space.spaceChildren.any((c) {
                      final room = client.getRoomById(RoomId(c.roomId ?? ''));
                      final network = room == null
                          ? null
                          : NetworkSounds.networkOf(room);
                      return network != null &&
                          problems.networks.contains(network);
                    }));

            return SizedBox(
              width: FluffyThemes.isColumnMode(context)
                  ? FluffyThemes.railWidth
                  : FluffyThemes.railWidth - 8,
              child: Column(
                children: [
                  Expanded(
                    child: IconTheme.merge(
                      data: IconThemeData(size: 24 * FluffyThemes.railScale),
                      child: ListView.builder(
                        padding: EdgeInsets.symmetric(vertical: 4),
                        scrollDirection: Axis.vertical,
                        itemCount: allSpaces.length + 4,
                        itemBuilder: (context, i) {
                          final hiddenListOpen =
                              activeFilter == ActiveFilter.archived ||
                              activeFilter == ActiveFilter.blocked;
                          if (i == 0) {
                            return NaviRailItem(
                              isSelected:
                                  activeSpaceId == null && !hiddenListOpen,
                              onTap: onGoToChats,
                              icon: const Padding(
                                padding: EdgeInsets.all(6.0),
                                child: Icon(Icons.forum_outlined),
                              ),
                              selectedIcon: const Padding(
                                padding: EdgeInsets.all(6.0),
                                child: Icon(Icons.forum),
                              ),
                              toolTip: L10n.of(context).chats,
                              // Same rooms as the Unread filter: not archived/blocked, no spaces.
                              unreadBadgeFilter: (room) =>
                                  !room.isHiddenFromInbox && !room.isSpace,
                            );
                          }
                          // LJ fork: Archived and Blocked lists under Chats.
                          if (i == 1 || i == 2) {
                            final filter = i == 1
                                ? ActiveFilter.archived
                                : ActiveFilter.blocked;
                            return NaviRailItem(
                              isSelected:
                                  activeSpaceId == null &&
                                  activeFilter == filter,
                              onTap: () => onGoToFilter(filter),
                              icon: Padding(
                                padding: const EdgeInsets.all(6.0),
                                child: Icon(
                                  i == 1
                                      ? Icons.archive_outlined
                                      : Icons.block_outlined,
                                ),
                              ),
                              selectedIcon: Padding(
                                padding: const EdgeInsets.all(6.0),
                                child: Icon(
                                  i == 1 ? Icons.archive : Icons.block,
                                ),
                              ),
                              toolTip: filter.toLocalizedString(context),
                            );
                          }
                          i -= 3;
                          if (i == allSpaces.length) {
                            return NaviRailItem(
                              isSelected: false,
                              // LJ fork: the rail lists networks, so + adds one.
                              onTap: () =>
                                  context.go('/rooms/settings/networks'),
                              icon: const Padding(
                                padding: EdgeInsets.all(6.0),
                                child: Icon(Icons.add),
                              ),
                              toolTip: 'Connect a network',
                            );
                          }
                          final space = allSpaces[i];
                          final displayname = allSpaces[i]
                              .getLocalizedDisplayname(
                                MatrixLocals(L10n.of(context)),
                              );
                          final spaceChildrenIds = space.spaceChildren
                              .map((c) => c.roomId)
                              .toSet();
                          final problem = hasProblem(space);
                          return NaviRailItem(
                            toolTip: problem
                                ? '$displayname: signed out, see Settings > Networks'
                                : displayname,
                            problem: problem,
                            isSelected: activeSpaceId == space.id,
                            onTap: () => onGoToSpaceId(allSpaces[i].id),
                            unreadBadgeFilter: (room) =>
                                spaceChildrenIds.contains(room.id) &&
                                !room.isHiddenFromInbox,
                            icon: Avatar(
                              mxContent: allSpaces[i].avatar,
                              name: displayname,
                              size: 34 * FluffyThemes.railScale,
                              shapeBorder: RoundedSuperellipseBorder(
                                side: BorderSide(
                                  width: 1,
                                  color: Theme.of(context).dividerColor,
                                ),
                                borderRadius: BorderRadius.circular(
                                  AppConfig.spaceBorderRadius,
                                ),
                              ),
                              borderRadius: BorderRadius.circular(
                                AppConfig.spaceBorderRadius,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  if (footer != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: footer,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
