// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_text_zoom.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/pages/chat_list/chat_list_swipe.dart';
import 'package:fluffychat/pages/chat_list/dummy_chat_list_item.dart';
import 'package:fluffychat/pages/chat_list/folder_row.dart';
import 'package:fluffychat/pages/chat_list/merge_suggestions_tile.dart';
import 'package:fluffychat/pages/chat_list/message_search_results.dart';
import 'package:fluffychat/pages/chat_list/pinned_chats_row.dart';
import 'package:fluffychat/pages/chat_list/recent_searches.dart';
import 'package:fluffychat/pages/chat_list/search_title.dart';
import 'package:fluffychat/pages/chat_list/space_view.dart';
import 'package:fluffychat/utils/code_senders.dart';
import 'package:fluffychat/utils/folded_tags.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merge_suggestions.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/stream_extension.dart';
import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/public_room_dialog.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import '../../widgets/adaptive_dialogs/user_dialog.dart';
import '../../widgets/matrix.dart';
import 'chat_list_header.dart';

class ChatListViewBody extends StatelessWidget {
  final ChatListController controller;

  const ChatListViewBody(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final client = Matrix.of(context).client;
    final activeSpace = controller.activeSpaceId;
    if (activeSpace != null && !controller.isNetworkSpaceActive) {
      return SpaceView(
        key: ValueKey(activeSpace),
        spaceId: activeSpace,
        onBack: controller.clearActiveSpace,
        onChatTab: controller.onChatTap,
        activeChat: controller.activeChat,
        setActiveSpace: controller.setActiveSpace,
      );
    }
    final spaces = client.rooms.where((r) => r.isSpace);
    final spaceDelegateCandidates = <String, Room>{};
    for (final space in spaces) {
      for (final spaceChild in space.spaceChildren) {
        final roomId = spaceChild.roomId;
        if (roomId == null) continue;
        spaceDelegateCandidates[roomId] = space;
      }
    }

    final publicRooms = controller.roomSearchResult?.chunk
        .where((room) => room.roomType != 'm.space')
        .toList();
    final publicSpaces = controller.roomSearchResult?.chunk
        .where((room) => room.roomType == 'm.space')
        .toList();
    final userSearchResult = controller.userSearchResult;
    const dummyChatCount = 4;
    final filter = controller.searchController.text.toLowerCase();
    return StreamBuilder(
      key: ValueKey(client.userID.toString()),
      stream: client.onSync.stream
          .where((s) => s.hasRoomUpdate || (s.accountData?.isNotEmpty ?? false))
          .rateLimit(const Duration(seconds: 1)),
      builder: (context, _) {
        final l10n = MatrixLocals(L10n.of(context));
        final rooms = controller.filteredRooms
            .where(
              (room) =>
                  (controller.isNetworkSpaceActive ||
                      !AppSettings.hideRoomsInSpaces.value ||
                      spaceDelegateCandidates[room.id] == null) &&
                  // LJ fork: drop non-matches here, not as zero-height rows:
                  // those made the list build every chat (~1000) and leaving
                  // search froze for seconds tearing them down.
                  (filter.isEmpty ||
                      room
                          .mergedDisplayname(l10n)
                          .toLowerCase()
                          .contains(filter)),
            )
            .toList();
        // LJ fork: pinned chats move out of the list into an avatar grid.
        final showPinned =
            !controller.isSearchMode &&
            controller.activeFilter == ActiveFilter.allChats;
        final pinned = showPinned
            ? PinnedChatsRow.sortByPinOrder(
                rooms.where((r) => r.isFavourite).toList(),
              )
            : <Room>[];
        if (pinned.isNotEmpty) rooms.removeWhere(pinned.contains);
        // LJ fork: verification-code senders fold into one row, placed where
        // its newest code falls in the list.
        final codeRooms = showPinned && AppSettings.codesFolder.value
            ? rooms.where((r) => r.isCodeSender).toList()
            : <Room>[];
        if (codeRooms.isNotEmpty) rooms.removeWhere(codeRooms.contains);
        // Codes older than a day are spent: off the list until the next one.
        if (AppSettings.hideOldCodes.value) {
          final dayAgo = DateTime.now().subtract(const Duration(days: 1));
          codeRooms.removeWhere(
            (r) => r.latestEventReceivedTime.isBefore(dayAgo),
          );
        }
        final promoRooms = showPinned && AppSettings.promotionsFolder.value
            ? rooms.where((r) => r.isPromotionSender).toList()
            : <Room>[];
        if (promoRooms.isNotEmpty) rooms.removeWhere(promoRooms.contains);
        final unknownRooms = showPinned && AppSettings.unknownFolder.value
            ? client.unknownSenders(rooms)
            : <Room>[];
        if (unknownRooms.isNotEmpty) rooms.removeWhere(unknownRooms.contains);
        // LJ fork: folded tags too, each one row (a chat in two goes to the first).
        final folders = <({String? tag, List<Room> rooms})>[
          if (codeRooms.isNotEmpty) (tag: null, rooms: codeRooms),
          if (unknownRooms.isNotEmpty)
            (tag: FolderRow.unknownTag, rooms: unknownRooms),
          if (promoRooms.isNotEmpty)
            (tag: FolderRow.promotionsTag, rooms: promoRooms),
        ];
        if (showPinned) {
          for (final tag in client.foldedTags) {
            final tagged = rooms.where((r) => r.tags.containsKey(tag)).toList();
            if (tagged.isEmpty) continue;
            rooms.removeWhere(tagged.contains);
            folders.add((tag: tag, rooms: tagged));
          }
        }
        // Each folder sits where its newest chat would.
        DateTime newestOf(Object o) => o is Room
            ? o.latestEventReceivedTime
            : (o as ({String? tag, List<Room> rooms}))
                  .rooms
                  .first
                  .latestEventReceivedTime;
        final items = <Object>[...rooms];
        for (final f in folders) {
          final newest = newestOf(f);
          final at = items.indexWhere((o) => newestOf(o).isBefore(newest));
          items.insert(at < 0 ? items.length : at, f);
        }

        return ChatTextZoom(
          builder: (context, fontSizeFactor, zooming) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(fontSizeFactor)),
            child: CustomScrollView(
              physics: zooming ? const NeverScrollableScrollPhysics() : null,
              controller: controller.scrollController,
              slivers: [
                ChatListHeader(controller: controller),
                SliverList(
                  delegate: SliverChildListDelegate([
                    if (controller.showRecentSearches)
                      RecentSearchesList(onPick: controller.pickRecentSearch),
                    if (controller.isSearchMode) ...[
                      SearchTitle(
                        title: L10n.of(context).publicRooms,
                        icon: const Icon(Icons.explore_outlined),
                      ),
                      PublicRoomsHorizontalList(
                        publicRooms: publicRooms,
                        onOpen: controller.saveSearch,
                      ),
                      SearchTitle(
                        title: L10n.of(context).publicSpaces,
                        icon: const Icon(Icons.workspaces_outlined),
                      ),
                      PublicRoomsHorizontalList(
                        publicRooms: publicSpaces,
                        onOpen: controller.saveSearch,
                      ),
                      SearchTitle(
                        title: L10n.of(context).users,
                        icon: const Icon(Icons.group_outlined),
                      ),
                      AnimatedContainer(
                        clipBehavior: Clip.hardEdge,
                        decoration: const BoxDecoration(),
                        height:
                            userSearchResult == null ||
                                userSearchResult.results.isEmpty
                            ? 0
                            : 106,
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        child: userSearchResult == null
                            ? null
                            : ListView.builder(
                                scrollDirection: Axis.horizontal,
                                itemCount: userSearchResult.results.length,
                                itemBuilder: (context, i) => _SearchItem(
                                  title:
                                      userSearchResult.results[i].displayName ??
                                      userSearchResult
                                          .results[i]
                                          .userId
                                          .localpart,
                                  avatar: userSearchResult.results[i].avatarUrl,
                                  onPressed: () {
                                    controller.saveSearch();
                                    UserDialog.show(
                                      context: context,
                                      profile: userSearchResult.results[i],
                                    );
                                  },
                                ),
                              ),
                      ),
                    ],
                    if (pinned.isNotEmpty)
                      PinnedChatsRow(rooms: pinned, controller: controller),
                    if (showPinned)
                      if (client.mergeSuggestions case final s
                          when s.isNotEmpty)
                        MergeSuggestionsTile(s),
                    if (controller.isSearchMode)
                      SearchTitle(
                        title: L10n.of(context).chats,
                        icon: const Icon(Icons.forum_outlined),
                      ),
                    if (client.prevBatch != null &&
                        rooms.isEmpty &&
                        pinned.isEmpty &&
                        !controller.isSearchMode) ...[
                      Column(
                        mainAxisAlignment: .center,
                        children: [
                          Stack(
                            alignment: Alignment.center,
                            children: [
                              const Column(
                                mainAxisSize: .min,
                                children: [
                                  DummyChatListItem(
                                    opacity: 0.5,
                                    animate: false,
                                  ),
                                  DummyChatListItem(
                                    opacity: 0.3,
                                    animate: false,
                                  ),
                                ],
                              ),
                              Icon(
                                CupertinoIcons.chat_bubble_text_fill,
                                size: 128,
                                color: theme.colorScheme.secondary,
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Text(
                              client.rooms.isEmpty
                                  ? L10n.of(context).noChatsFoundHere
                                  : L10n.of(context).noMoreChatsFound,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 18,
                                color: theme.colorScheme.secondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ]),
                ),
                if (client.prevBatch == null)
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => DummyChatListItem(
                        opacity: (dummyChatCount - i) / dummyChatCount,
                        animate: true,
                      ),
                      childCount: dummyChatCount,
                    ),
                  ),
                if (client.prevBatch != null)
                  SliverSafeArea(
                    top: false,
                    right: false,
                    left: false,
                    sliver: SliverList.separated(
                      itemCount: items.length,
                      // LJ fork: thin line between rows (Settings → Appearance).
                      separatorBuilder: (context, _) =>
                          AppSettings.rowDividers.value
                          ? const Divider(height: 1, indent: 16, endIndent: 16)
                          : const SizedBox.shrink(),
                      itemBuilder: (BuildContext context, int i) {
                        final item = items[i];
                        final shaded = AppSettings.rowShading.value && i.isOdd;
                        if (item is! Room) {
                          final f = item as ({String? tag, List<Room> rooms});
                          return FolderRow(
                            key: Key('chat_list_folder_${f.tag}'),
                            rooms: f.rooms,
                            tag: f.tag,
                            controller: controller,
                            shaded: shaded,
                          );
                        }
                        final room = item;
                        final space = spaceDelegateCandidates[room.id];
                        return ChatListSwipe(
                          key: Key('chat_list_swipe_${room.id}'),
                          room: room,
                          space: space,
                          controller: controller,
                          child: ChatListItem(
                            room,
                            shaded: shaded,
                            space: space,
                            key: Key('chat_list_item_${room.id}'),
                            filter: filter,
                            onTap: () => controller.onChatTap(room),
                            onLongPress: (context) => controller
                                .chatContextAction(room, context, space),
                            activeChat:
                                controller.activeChat == room.id ||
                                room.client
                                    .mergedWith(room.id)
                                    .any((r) => r.id == controller.activeChat),
                          ),
                        );
                      },
                    ),
                  ),
                // LJ fork: message text matches below the matching chats.
                if (controller.isSearchMode)
                  SliverSafeArea(
                    top: false,
                    sliver: SliverToBoxAdapter(
                      child: MessageSearchResults(controller),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class PublicRoomsHorizontalList extends StatelessWidget {
  const PublicRoomsHorizontalList({
    super.key,
    required this.publicRooms,
    required this.onOpen,
  });

  final VoidCallback onOpen;
  final List<PublishedRoomsChunk>? publicRooms;

  @override
  Widget build(BuildContext context) {
    final publicRooms = this.publicRooms;
    return AnimatedContainer(
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(),
      height: publicRooms == null || publicRooms.isEmpty ? 0 : 106,
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      child: publicRooms == null
          ? null
          : ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: publicRooms.length,
              itemBuilder: (context, i) => _SearchItem(
                title:
                    publicRooms[i].name ??
                    publicRooms[i].canonicalAlias?.localpart ??
                    L10n.of(context).group,
                avatar: publicRooms[i].avatarUrl,
                onPressed: () {
                  onOpen();
                  showAdaptiveDialog(
                    context: context,
                    barrierDismissible: true,
                    builder: (c) => PublicRoomDialog(
                      roomAlias:
                          publicRooms[i].canonicalAlias ??
                          publicRooms[i].roomId,
                      chunk: publicRooms[i],
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _SearchItem extends StatelessWidget {
  final String title;
  final Uri? avatar;
  final void Function() onPressed;

  const _SearchItem({
    required this.title,
    this.avatar,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onPressed,
    child: SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: .min,
        children: [
          const SizedBox(height: 8),
          Avatar(mxContent: avatar, name: title),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              title,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
