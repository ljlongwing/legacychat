import 'package:fluffychat/utils/chat_linkifiers.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/saved_messages.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

final _url = RegExp(r'''https?://[^\s<>"']+''');

/// Distinct links in a message: plain-text URLs plus hrefs of formatted links.
List<String> messageLinks(String body, String? formattedBody) {
  final links = <String>{
    for (final m in _url.allMatches(body)) trimLinkEnd(m[0]!),
    for (final m in RegExp(
      r'''href=["'](https?://[^"']+)["']''',
    ).allMatches(formattedBody ?? ''))
      m[1]!.replaceAll('&amp;', '&'),
  };
  return links.toList();
}

/// Body as shown: bridges send links as markdown autolinks (<https://…>).
String copyText(String body) =>
    body.replaceAllMapped(RegExp(r'<(https?://[^\s<>]+)>'), (m) => m[1]!);

/// Extra right-click items for one message, shown after the selection items.
List<ContextMenuButtonItem> messageCopyItems(
  BuildContext context,
  Event event,
  Timeline timeline,
  VoidCallback hideMenu,
) {
  final display = event.getDisplayEvent(timeline);
  final body = copyText(display.body);
  void copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    hideMenu();
  }

  final links = messageLinks(
    body,
    display.content.tryGet<String>('formatted_body'),
  );
  return [
    ContextMenuButtonItem(label: 'Copy message', onPressed: () => copy(body)),
    ContextMenuButtonItem(
      label: 'Copy with timestamp',
      onPressed: () => copy(
        '[${event.originServerTs.localizedDetailedTime(context)}] '
        '${event.senderFromMemoryOrFallback.calcDisplayname()}: $body',
      ),
    ),
    ContextMenuButtonItem(
      label: event.room.client.isSaved(event.eventId)
          ? 'Unsave message'
          : 'Save message',
      onPressed: () {
        hideMenu();
        event.room.client.toggleSaved(event, body);
      },
    ),
    for (final link in links.take(3))
      ContextMenuButtonItem(
        label: links.length == 1
            ? 'Copy link'
            : 'Copy link: ${link.length > 40 ? '${link.substring(0, 40)}…' : link}',
        onPressed: () => copy(link),
      ),
  ];
}
