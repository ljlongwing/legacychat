import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/search_title.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/message_search.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// "Messages" section of the chat list search: text matches across all
/// chats; tapping one opens the chat scrolled to that message.
class MessageSearchResults extends StatefulWidget {
  final ChatListController controller;
  const MessageSearchResults(this.controller, {super.key});

  @override
  State<MessageSearchResults> createState() => _MessageSearchResultsState();
}

class _MessageSearchResultsState extends State<MessageSearchResults> {
  static const _collapsed = 5;
  ChatListController get controller => widget.controller;

  // LJ fork: search filters, applied to the hits on this device.
  bool _linkOnly = false;
  int? _days;
  String? _network, _sender;

  @override
  Widget build(BuildContext context) {
    final all = controller.messageSearchResult;
    if (all.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    String network(MessageSearchHit h) =>
        client.getRoomById(RoomId(h.roomId))?.bridgeProtocolName ?? 'Matrix';
    String who(MessageSearchHit h) => h.sender == client.userID
        ? 'You'
        : client
                  .getRoomById(RoomId(h.roomId))
                  ?.unsafeGetUserFromMemoryOrFallback(UserId(h.sender))
                  .calcDisplayname() ??
              h.sender;
    final since = _days == null
        ? null
        : DateTime.now().subtract(Duration(days: _days!));
    final hits = all
        .where(
          (h) =>
              (!_linkOnly || h.hasLink) &&
              (since == null || h.time.isAfter(since)) &&
              (_network == null || network(h) == _network) &&
              (_sender == null || who(h) == _sender),
        )
        .toList();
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
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Has link'),
                selected: _linkOnly,
                onSelected: (v) => setState(() => _linkOnly = v),
              ),
              _menuChip<int>(
                'When',
                {7: 'Past week', 31: 'Past month', 365: 'Past year'},
                _days,
                (v) => _days = v,
              ),
              _menuChip<String>(
                'Network',
                {for (final n in all.map(network).toSet()) n: n},
                _network,
                (v) => _network = v,
              ),
              _menuChip<String>(
                'From',
                {for (final n in all.map(who).toSet()) n: n},
                _sender,
                (v) => _sender = v,
              ),
            ],
          ),
        ),
        if (hits.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text('No messages match these filters'),
          ),
        for (final hit in shown)
          Builder(
            builder: (context) {
              final room = client.getRoomById(RoomId(hit.roomId));
              final roomName =
                  room?.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  ) ??
                  hit.roomId;
              final sender = hit.sender == client.userID
                  ? 'You'
                  : room
                            ?.unsafeGetUserFromMemoryOrFallback(
                              UserId(hit.sender),
                            )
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
                onTap: () {
                  controller.saveSearch();
                  context.go(
                    Uri(
                      path: '/rooms/${hit.roomId}',
                      queryParameters: {
                        'event': hit.eventId,
                        'highlight': controller.searchController.text.trim(),
                      },
                    ).toString(),
                  );
                },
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

  /// A chip that opens a menu; "Any" clears it.
  Widget _menuChip<T>(
    String label,
    Map<T, String> options,
    T? current,
    void Function(T?) set,
  ) => PopupMenuButton<T?>(
    onSelected: (v) => setState(() => set(v)),
    itemBuilder: (_) => [
      // A null value counts as "cancelled", so clear it in onTap.
      PopupMenuItem<T?>(
        onTap: () => setState(() => set(null)),
        child: Text('Any ${label.toLowerCase()}'),
      ),
      for (final e in options.entries)
        PopupMenuItem<T?>(value: e.key, child: Text(e.value)),
    ],
    child: Chip(
      label: Text(current == null ? label : options[current] ?? label),
      backgroundColor: current == null
          ? null
          : Theme.of(context).colorScheme.secondaryContainer,
      avatar: const Icon(Icons.arrow_drop_down, size: 18),
    ),
  );
}
