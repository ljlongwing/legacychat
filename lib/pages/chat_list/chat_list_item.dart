// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/active_call_indicator.dart';
import 'package:fluffychat/pages/chat_list/unread_bubble.dart';
import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:fluffychat/utils/custom_chat_avatar.dart';
import 'package:fluffychat/utils/failed_sends.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/room_status_extension.dart';
import 'package:fluffychat/widgets/hover_builder.dart';
import 'package:fluffychat/widgets/typing_animation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../config/themes.dart';
import '../../utils/date_time_extension.dart';
import '../../widgets/avatar.dart';

// LJ fork: denser rows, closer to Beeper (was 48 px avatar, 16 px padding);
// Settings > Style > Profile picture size scales it.
const double _baseAvatarSize = 34;

class ChatListItem extends StatelessWidget {
  final Room room;
  final Room? space;
  final bool shaded; // LJ fork: every-other-row shading
  final bool activeChat;
  final void Function(BuildContext context)? onLongPress;
  final void Function()? onForget;
  final void Function() onTap;
  final String? filter;

  const ChatListItem(
    this.room, {
    this.activeChat = false,
    required this.onTap,
    this.onLongPress,
    this.onForget,
    this.filter,
    this.space,
    this.shaded = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final avatarSize = (_baseAvatarSize * AppSettings.avatarSizeFactor.value)
        .roundToDouble();
    // Grows with the text size (pinch zoom), still whole pixels.
    final lineHeight = MediaQuery.textScalerOf(
      context,
    ).scale(20).ceilToDouble();
    final theme = Theme.of(context);

    final isMuted = room.pushRuleState != PushRuleState.notify;
    final typingText = room.getLocalizedTypingText(context);
    final lastEvent = room.lastEvent;
    final ownMessage = lastEvent?.senderId == room.client.userID;
    final directChatMatrixId = room.directChatMatrixID;
    final isDirectChat = directChatMatrixId != null;
    final hasNotifications = room.notificationCount > 0;
    final backgroundColor = activeChat
        ? theme.colorScheme.secondaryContainer
        : null;
    final space = this.space;
    final displayname = room.mergedDisplayname(MatrixLocals(L10n.of(context)));
    final filter = this.filter;
    if (filter != null && !displayname.toLowerCase().contains(filter)) {
      return const SizedBox.shrink();
    }

    final needLastEventSender =
        lastEvent != null &&
        room.getState(EventTypes.RoomMember, lastEvent.senderId) == null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        clipBehavior: Clip.hardEdge,
        color:
            backgroundColor ??
            (shaded ? theme.colorScheme.surfaceContainerHigh : null),
        child: FutureBuilder(
          future: room.name.isEmpty ? room.loadHeroUsers() : null,
          // Right-click anywhere on the row opens the same menu as long-press.
          builder: (context, _) => GestureDetector(
            onSecondaryTap: () => onLongPress?.call(context),
            child: HoverBuilder(
              builder: (context, listTileHovered) => ListTile(
                // 5 (was 3): with 3 the row was shorter than the avatar
                // and the rounded row clip cut off the top of the circle.
                minVerticalPadding: 5,
                // Row grows with the profile picture size setting, or a big
                // picture is clipped at the top.
                minTileHeight: avatarSize + 10,
                titleAlignment: ListTileTitleAlignment.center,
                dense: true,
                visualDensity: const VisualDensity(vertical: -4),
                horizontalTitleGap: 10,
                minLeadingWidth: avatarSize,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                onLongPress: () => onLongPress?.call(context),
                // ListTile caps the leading slot at 32 px tall; let the picture
                // keep its full size, centered on the row.
                leading: SizedBox(
                  width: avatarSize,
                  child: OverflowBox(
                    minHeight: avatarSize,
                    maxHeight: avatarSize,
                    child: HoverBuilder(
                      builder: (context, hovered) => AnimatedScale(
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        scale: hovered ? 1.1 : 1.0,
                        child: SizedBox(
                          width: avatarSize,
                          height: avatarSize,
                          child: Stack(
                            // Avatar is a bit larger than the box; don't shave its top.
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                bottom: 0,
                                right: 0,
                                child: Avatar(
                                  shapeBorder: room.isSpace
                                      ? RoundedSuperellipseBorder(
                                          side: BorderSide(
                                            width: 1,
                                            color: theme.dividerColor,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            AppConfig.spaceBorderRadius,
                                          ),
                                        )
                                      : null,
                                  borderRadius: room.isSpace
                                      ? BorderRadius.circular(
                                          AppConfig.spaceBorderRadius,
                                        )
                                      : null,
                                  icon: room.isDirectChat ? null : Icons.group,
                                  mxContent: room.displayAvatar,
                                  size: avatarSize,
                                  name: displayname,
                                  presenceUserId: directChatMatrixId,
                                  presenceBackgroundColor: backgroundColor,
                                  onTap: () => onLongPress?.call(context),
                                ),
                              ),
                              // Small network logo in front, bottom-right (Beeper style).
                              if (space != null && space.avatar != null)
                                Positioned(
                                  bottom: -2,
                                  right: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(1),
                                    decoration: BoxDecoration(
                                      color:
                                          backgroundColor ??
                                          theme.colorScheme.surface,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Avatar(
                                      mxContent: space.avatar,
                                      name: space.getLocalizedDisplayname(),
                                      size: 14,
                                    ),
                                  ),
                                ),
                              Positioned(
                                top: 0,
                                right: 0,
                                child: GestureDetector(
                                  onTap: () => onLongPress?.call(context),
                                  child: AnimatedScale(
                                    duration: FluffyThemes.animationDuration,
                                    curve: FluffyThemes.animationCurve,
                                    scale: listTileHovered ? 1.0 : 0.0,
                                    child: Material(
                                      color: backgroundColor,
                                      borderRadius: BorderRadius.circular(16),
                                      child: const Icon(
                                        Icons.arrow_drop_down_circle_outlined,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // LJ fork: fixed whole-pixel line heights. The typing dots (and
                // other swaps) changed a row's height by a fraction of a pixel,
                // shifting every row below off the pixel grid: icons and chips,
                // which snap to pixels, visibly jumped 1 px while text didn't.
                title: SizedBox(
                  height: lineHeight,
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          displayname,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: room.isUnread
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                        ),
                      ),
                      if (isMuted)
                        const Padding(
                          padding: EdgeInsets.only(left: 4.0),
                          child: Icon(
                            Icons.notifications_off_outlined,
                            size: 16,
                          ),
                        ),
                      if (room.isLowPriority)
                        Padding(
                          padding: EdgeInsets.only(
                            right: hasNotifications ? 4.0 : 0.0,
                          ),
                          child: Icon(
                            Icons.low_priority,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      if (room.isFavourite)
                        Padding(
                          padding: EdgeInsets.only(
                            right: hasNotifications ? 4.0 : 0.0,
                          ),
                          child: Icon(
                            Icons.push_pin,
                            size: 16,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      if (!room.isSpace && room.membership != Membership.invite)
                        Padding(
                          padding: const EdgeInsets.only(left: 4.0),
                          child: Text(
                            room.latestEventReceivedTime.localizedTimeShort(
                              context,
                            ),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: room.hasNewMessages
                                  ? FontWeight.bold
                                  : null,
                              color: room.highlightCount >= 1
                                  ? theme.colorScheme.error
                                  : room.hasNewMessages
                                  ? theme.colorScheme.primary
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                subtitle: SizedBox(
                  height: lineHeight,
                  child: Row(
                    children: [
                      if (room.hasActiveMatrixRtcCall)
                        Padding(
                          padding: const EdgeInsets.only(right: 4.0),
                          child: ActiveCallIndicator(room: room),
                        ),
                      if (typingText.isEmpty &&
                          ownMessage &&
                          room.lastEvent?.status.isSending == true) ...[
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      if (typingText.isEmpty &&
                          (FailedSends.has(room) ||
                              isFailedSendPreview(
                                room.lastEvent,
                                room.client.userID,
                              ))) ...[
                        Icon(
                          Icons.error,
                          size: 16,
                          color: theme.colorScheme.error,
                          semanticLabel: 'Not sent',
                        ),
                        const SizedBox(width: 4),
                      ],
                      AnimatedSize(
                        clipBehavior: Clip.hardEdge,
                        duration: FluffyThemes.animationDuration,
                        curve: FluffyThemes.animationCurve,
                        child: typingText.isNotEmpty
                            ? Padding(
                                padding: const EdgeInsets.only(right: 4.0),
                                child: TypingAnimation(size: 4.0),
                              )
                            : room.lastEvent?.relationshipType ==
                                  RelationshipTypes.thread
                            ? Container(
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: theme.colorScheme.outline,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppConfig.borderRadius,
                                  ),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8.0,
                                ),
                                margin: const EdgeInsets.only(right: 4.0),
                                child: Row(
                                  mainAxisSize: .min,
                                  children: [
                                    Icon(
                                      Icons.message_outlined,
                                      size: 12,
                                      color: theme.colorScheme.outline,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      L10n.of(context).thread,
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      Expanded(
                        child:
                            room.isSpace && room.membership == Membership.join
                            ? Text(
                                L10n.of(
                                  context,
                                ).countChats(room.spaceChildren.length),
                              )
                            : typingText.isNotEmpty
                            ? Text(
                                typingText,
                                style: TextStyle(
                                  color: theme.colorScheme.primary,
                                ),
                                maxLines: 1,
                                softWrap: false,
                              )
                            : FutureBuilder(
                                key: ValueKey(
                                  '${lastEvent?.eventId}_${lastEvent?.type}_${lastEvent?.redacted}',
                                ),
                                future: needLastEventSender
                                    ? lastEvent.fetchSenderUser()
                                    : null,
                                builder: (context, snapshot) {
                                  var body = lastEvent?.calcLocalizedBody(
                                    MatrixLocals(L10n.of(context)),
                                    hideReply: true,
                                    hideEdit: true,
                                    plaintextBody: true,
                                    removeMarkdown: true,
                                  );
                                  // LJ fork: a reaction as the preview, e.g.
                                  // "Gina: Reacted ❤️" (sender added below).
                                  if (lastEvent?.type == EventTypes.Reaction) {
                                    final key = lastEvent!.content
                                        .tryGetMap<String, Object?>(
                                          'm.relates_to',
                                        )
                                        ?.tryGet<String>('key');
                                    body = lastEvent.redacted || key == null
                                        ? 'Removed a reaction'
                                        : 'Reacted $key';
                                  }
                                  // LJ fork: media with a caption previews the
                                  // caption (body differs from the filename).
                                  final caption = lastEvent?.content
                                      .tryGet<String>('body');
                                  final fileName = lastEvent?.content
                                      .tryGet<String>('filename');
                                  if (lastEvent != null &&
                                      lastEvent.hasAttachment &&
                                      fileName != null &&
                                      caption != null &&
                                      caption.isNotEmpty &&
                                      caption != fileName) {
                                    final icon =
                                        switch (lastEvent.messageType) {
                                          MessageTypes.Image => '🖼️',
                                          MessageTypes.Video => '🎞️',
                                          MessageTypes.Audio => '🎵',
                                          _ => '📎',
                                        };
                                    body = '$icon ${caption.split('\n').first}';
                                  }
                                  // One line, like Beeper: fold multi-line bodies.
                                  body = body?.replaceAll(
                                    RegExp(r'\s*\n\s*'),
                                    ' ',
                                  );
                                  if (lastEvent != null &&
                                      body != null &&
                                      (!isDirectChat ||
                                          directChatMatrixId !=
                                              room.lastEvent?.senderId)) {
                                    body = L10n.of(context).senderMessage(
                                      lastEvent.senderId == room.client.userID
                                          ? L10n.of(context).you
                                          : snapshot.data?.calcDisplayname() ??
                                                lastEvent
                                                    .senderFromMemoryOrFallback
                                                    .calcDisplayname(),
                                      body,
                                    );
                                  }
                                  return Text(
                                    room.membership == Membership.invite
                                        ? room
                                                  .getState(
                                                    EventTypes.RoomMember,
                                                    room.client.userID!,
                                                  )
                                                  ?.content
                                                  .tryGet<String>('reason') ??
                                              (isDirectChat
                                                  ? L10n.of(
                                                      context,
                                                    ).newChatRequest
                                                  : L10n.of(
                                                      context,
                                                    ).inviteGroupChat)
                                        : body ??
                                              L10n.of(context).noMessagesYet,
                                    softWrap: false,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: room.isUnread
                                          ? FontWeight.w600
                                          : null,
                                      decoration:
                                          room.lastEvent?.redacted == true
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(width: 8),
                      UnreadBubble(room: room),
                      // Beeper-style quick archive, shown while hovering.
                      if (listTileHovered && !PlatformInfos.isMobile)
                        IconButton(
                          tooltip: room.isInboxArchived
                              ? L10n.of(context).unarchive
                              : L10n.of(context).archive,
                          iconSize: 18,
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 24,
                            height: 20,
                          ),
                          icon: Icon(
                            room.isInboxArchived
                                ? Icons.unarchive_outlined
                                : Icons.archive_outlined,
                          ),
                          onPressed: () =>
                              room.setInboxArchived(!room.isInboxArchived),
                        ),
                    ],
                  ),
                ),
                onTap: onTap,
                trailing: onForget == null
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.delete_outlined),
                        onPressed: onForget,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
