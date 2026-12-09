import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/search_title.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/message_search.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// "Messages" section of the chat list search: text matches across all
/// chats; tapping one opens the chat scrolled to that message.
class MessageSearchResults extends StatelessWidget {
  final ChatListController controller;
  const MessageSearchResults(this.controller, {super.key});

  static const _collapsed = 5;

  @override
  Widget build(BuildContext context) {
    final hits = controller.messageSearchResult;
    if (hits.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    final shown = controller.showAllMessageHits
        ? hits
        : hits.take(_collapsed).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SearchTitle(
          title: 'Messages',
          icon: const Icon(Icons.chat_bubble_outline),
        ),
        for (final hit in shown)
          Builder(
            builder: (context) {
              final room = client.getRoomById(hit.roomId);
              final roomName =
                  room?.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  ) ??
                  hit.roomId;
              final sender = hit.sender == client.userID
                  ? 'You'
                  : room
                            ?.unsafeGetUserFromMemoryOrFallback(hit.sender)
                            .calcDisplayname() ??
                        hit.sender;
              final isDm = room?.isDirectChat ?? false;
              return ListTile(
                dense: true,
                leading: Avatar(
                  mxContent: room?.avatar,
                  name: roomName,
                  icon: isDm ? null : Icons.group,
                  size: 40,
                ),
                title: Row(
                  children: [
                    Expanded(
                      child: Text(
                        roomName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      hit.time.localizedTimeShort(context),
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  ],
                ),
                subtitle: Text.rich(
                  TextSpan(
                    children: [
                      // DMs: the other person is the chat; show "You:" only.
                      if (!isDm || hit.sender == client.userID)
                        TextSpan(text: '$sender: '),
                      ...snippetSpans(
                        hit.snippet,
                        TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => context.go(
                  Uri(
                    path: '/rooms/${hit.roomId}',
                    queryParameters: {
                      'event': hit.eventId,
                      'highlight': controller.searchController.text.trim(),
                    },
                  ).toString(),
                ),
              );
            },
          ),
        if (!controller.showAllMessageHits && hits.length > _collapsed)
          TextButton(
            onPressed: controller.showAllMessages,
            child: Text('Show all ${hits.length} messages'),
          ),
      ],
    );
  }
}
