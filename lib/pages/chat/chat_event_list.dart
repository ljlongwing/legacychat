// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/chat_text_zoom.dart';
import 'package:fluffychat/pages/chat/encryption_info.dart';
import 'package:fluffychat/pages/chat/events/message.dart';
import 'package:fluffychat/pages/chat/events/message_copy_menu.dart';
import 'package:fluffychat/pages/chat/seen_by_row.dart';
import 'package:fluffychat/pages/chat/typing_indicators.dart';
import 'package:fluffychat/utils/account_config.dart';
import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/mxc_image_viewer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

import '../../config/app_config.dart';
import '../../utils/date_time_extension.dart';

class ChatEventList extends StatelessWidget {
  final ChatController controller;

  const ChatEventList({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final timeline = controller.timeline;
    final theme = Theme.of(context);

    if (controller.room.membership == .invite) {
      final room = controller.room;
      final inviteState = room.unsafeGetUserFromMemoryOrFallback(
        room.client.userID!,
      );
      final sender = room
          .unsafeGetUserFromMemoryOrFallback(inviteState.senderId)
          .calcDisplayname();
      final nameOrAlias = room.name.isNotEmpty
          ? room.name
          : room.canonicalAlias.isNotEmpty
          ? room.canonicalAlias
          : null;
      final roomAvatar = room.avatar;

      return Center(
        child: Container(
          padding: const EdgeInsets.all(32.0),
          alignment: .center,
          constraints: BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisAlignment: .center,
            crossAxisAlignment: .center,
            spacing: 16,
            children: [
              Avatar(
                mxContent: roomAvatar,
                name: room.getLocalizedDisplayname(),
                size: Avatar.defaultSize * 2.5,
                onTap: roomAvatar != null
                    ? () => showDialog(
                        context: context,
                        builder: (_) => MxcImageViewer(roomAvatar),
                      )
                    : null,
                borderRadius: room.isSpace
                    ? BorderRadius.circular(AppConfig.spaceBorderRadius * 2.5)
                    : null,
              ),
              Text(
                nameOrAlias == null
                    ? L10n.of(context).youInvitedBy(sender)
                    : room.isSpace
                    ? L10n.of(
                        context,
                      ).senderHasInvitedYouToTheSpace(sender, nameOrAlias)
                    : L10n.of(
                        context,
                      ).senderHasInvitedYouToTheChat(sender, nameOrAlias),
                textAlign: .center,
              ),
            ],
          ),
        ),
      );
    }

    if (timeline == null) {
      return const Center(child: CupertinoActivityIndicator());
    }

    final colors = [theme.secondaryBubbleColor, theme.bubbleColor];

    final horizontalPadding = FluffyThemes.isColumnMode(context) ? 8.0 : 0.0;

    final events = controller.visibleEvents();
    if (events.isNotEmpty) controller.onEventsDrawn();
    // Read-up-to time per timeline (merged chats have several).
    final readTimes = <Timeline, Map<String, DateTime>>{};

    // create a map of eventId --> index to greatly improve performance of
    // ListView's findChildIndexCallback
    final thisEventsKeyMap = <String, int>{};
    for (var i = 0; i < events.length; i++) {
      thisEventsKeyMap[events[i].eventId] = i;
    }

    final hasWallpaper =
        controller.room.client.applicationAccountConfig.wallpaperUrl != null;

    return SelectionArea(
      contextMenuBuilder: (context, state) {
        final clicked = controller.rightClickedEvent;
        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: state.contextMenuAnchors,
          buttonItems: [
            // "Select all" would select the entire chat history; drop it.
            ...state.contextMenuButtonItems.where(
              (i) => i.type != ContextMenuButtonType.selectAll,
            ),
            // Only if this right-click landed on a message (not empty space).
            if (clicked != null && clicked.at == controller.lastRightClickAt)
              ...messageCopyItems(
                context,
                clicked.event,
                controller.timelineOf(clicked.event),
                state.hideToolbar,
              ),
          ],
        );
      },
      child: Listener(
        onPointerDown: (e) {
          if (e.buttons & kSecondaryMouseButton != 0) {
            controller.lastRightClickAt = e.timeStamp;
          }
        },
        child: ChatTextZoom(
          builder: (context, fontSizeFactor, zooming) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(fontSizeFactor)),
            child: ListView.custom(
              physics: zooming ? const NeverScrollableScrollPhysics() : null,
              padding: EdgeInsets.only(
                top: 8 + MediaQuery.paddingOf(context).top,
                bottom:
                    8 +
                    (controller.inputBarHeight ??
                        (72 + (FluffyThemes.isColumnMode(context) ? 16 : 0))),
                left: horizontalPadding,
                right: horizontalPadding,
              ),
              reverse: true,
              // LJ fork: build messages ~2 screens ahead so link previews and
              // images load before they scroll into view.
              scrollCacheExtent: const ScrollCacheExtent.viewport(2),
              controller: controller.scrollController,
              keyboardDismissBehavior: PlatformInfos.isIOS
                  ? ScrollViewKeyboardDismissBehavior.onDrag
                  : ScrollViewKeyboardDismissBehavior.manual,
              childrenDelegate: SliverChildBuilderDelegate(
                (BuildContext context, int i) {
                  // Footer to display typing indicator and read receipts:
                  if (i == 0) {
                    if (timeline.canRequestFuture) {
                      return Center(
                        child: TextButton.icon(
                          onPressed: timeline.isRequestingFuture
                              ? null
                              : controller.requestFuture,
                          icon: timeline.isRequestingFuture
                              ? CircularProgressIndicator.adaptive(
                                  strokeWidth: 2,
                                )
                              : const Icon(Icons.arrow_downward_outlined),
                          label: Text(L10n.of(context).loadMore),
                        ),
                      );
                    }
                    return Column(
                      mainAxisSize: .min,
                      children: [
                        if (events.isNotEmpty)
                          SeenByRow(
                            event: events.first,
                            timeline: controller.timelineOf(events.first),
                          ),
                        TypingIndicators(controller),
                        EncryptionInfo(room: controller.room),
                      ],
                    );
                  }

                  // Request history button or progress indicator:
                  if (i == events.length + 1) {
                    if (controller.activeThreadId != null ||
                        !controller.canRequestHistory) {
                      return const SizedBox.shrink();
                    }
                    return Builder(
                      builder: (context) {
                        final visibleIndex = timeline.events.lastIndexWhere(
                          (event) =>
                              !event.isCollapsedState && event.isVisibleInGui,
                        );
                        // Merged: reaching the end means the cutoff hides the
                        // rest, so always load more.
                        if (controller.isMerged ||
                            visibleIndex > timeline.events.length - 50) {
                          WidgetsBinding.instance.addPostFrameCallback(
                            controller.requestHistory,
                          );
                        }
                        return Center(
                          child: TextButton.icon(
                            onPressed: controller.isRequestingHistory
                                ? null
                                : controller.requestHistory,
                            icon: controller.isRequestingHistory
                                ? CircularProgressIndicator.adaptive(
                                    strokeWidth: 2,
                                  )
                                : const Icon(Icons.arrow_upward_outlined),
                            label: Text(L10n.of(context).loadMore),
                          ),
                        );
                      },
                    );
                  }
                  i--;

                  // The message at this index:
                  final event = events[i];
                  final animateIn =
                      (event.transactionId ?? event.eventId) ==
                      controller.animateInEventId;

                  final nextEvent = i + 1 < events.length
                      ? events[i + 1]
                      : null;
                  final previousEvent = i > 0 ? events[i - 1] : null;

                  // Collapsed state event
                  final canExpand =
                      event.isCollapsedState &&
                      nextEvent?.isCollapsedState == true &&
                      previousEvent?.isCollapsedState != true;
                  final isCollapsed =
                      event.isCollapsedState &&
                      previousEvent?.isCollapsedState == true &&
                      !controller.expandedEventIds.contains(event.eventId);

                  final displayDate =
                      event.type == EventTypes.RoomCreate ||
                      nextEvent == null ||
                      !event.originServerTs.sameDay(nextEvent.originServerTs);

                  // Merged chats: mark where the conversation moves to another
                  // network (events are newest first, so compare with the older).
                  final network =
                      controller.isMerged &&
                          !event.isCollapsedState &&
                          (nextEvent == null ||
                              nextEvent.roomId != event.roomId)
                      ? controller.timelineOf(event).room.bridgeProtocolName
                      : null;

                  return AutoScrollTag(
                    key: ValueKey(event.transactionId ?? event.eventId),
                    index: i,
                    controller: controller.scrollController,
                    child: Column(
                      mainAxisSize: .min,
                      children: [
                        if (!isCollapsed && displayDate)
                          Padding(
                            padding: const EdgeInsets.only(
                              top: 8.0,
                              bottom: 16.0,
                            ),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Material(
                                  borderRadius: BorderRadius.circular(
                                    AppConfig.borderRadius * 2,
                                  ),
                                  color: theme.colorScheme.inverseSurface
                                      .withAlpha(200),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8.0,
                                      vertical: 2.0,
                                    ),
                                    child: Text(
                                      event.originServerTs.localizedDate(
                                        context,
                                      ),
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color:
                                            theme.colorScheme.onInverseSurface,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (network != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 2),
                            child: Center(
                              child: Text(
                                'via $network',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: theme.colorScheme.outline,
                                ),
                              ),
                            ),
                          ),
                        Listener(
                          onPointerDown: (e) {
                            if (e.buttons & kSecondaryMouseButton != 0) {
                              controller.rightClickedEvent = (
                                event: event,
                                at: e.timeStamp,
                              );
                            }
                          },
                          child: Message(
                            event,
                            bigEmojis: controller.bigEmojis,
                            animateIn: animateIn,
                            onSwipe: () =>
                                controller.replyAction(replyTo: event),
                            onInfoTab: controller.showEventInfo,
                            onMention: () => controller.sendController.text +=
                                '${event.senderFromMemoryOrFallback.mention} ',
                            highlightMarker:
                                controller.scrollToEventIdMarker ==
                                event.eventId,
                            readBy: readersOf(
                              readTimes.putIfAbsent(
                                controller.timelineOf(event),
                                () => othersReadTimes(
                                  controller.timelineOf(event),
                                ),
                              ),
                              event.originServerTs,
                            ),
                            highlightTerms:
                                controller.scrollToEventIdMarker ==
                                    event.eventId
                                ? controller.highlightTerms
                                : const [],
                            onSelect: controller.onSelectMessage,
                            onReadAloud: controller.readSelectedAloud,
                            scrollToEventId: controller.scrollToEventId,
                            longPressSelect:
                                controller.selectedEvents.isNotEmpty,
                            selected: controller.selectedEvents.any(
                              (e) => e.eventId == event.eventId,
                            ),
                            singleSelected:
                                controller
                                    .selectedEvents
                                    .singleOrNull
                                    ?.eventId ==
                                event.eventId,
                            onEdit: controller.editSelectedEventAction,
                            timeline: controller.timelineOf(event),
                            displayReadMarker:
                                i > 0 &&
                                controller.readMarkerEventId == event.eventId,
                            nextEvent: nextEvent,
                            previousEvent: previousEvent,
                            wallpaperMode: hasWallpaper,
                            scrollController: controller.scrollController,
                            colors: colors,
                            isCollapsed: isCollapsed,
                            enterThread: controller.activeThreadId == null
                                ? controller.enterThread
                                : null,
                            onExpand: canExpand
                                ? () => controller.expandEventsFrom(
                                    event,
                                    !controller.expandedEventIds.contains(
                                      event.eventId,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ],
                    ),
                  );
                },
                childCount: events.length + 2,
                findChildIndexCallback: (key) =>
                    controller.findChildIndexCallback(key, thisEventsKeyMap),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
