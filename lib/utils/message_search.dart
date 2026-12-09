import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// One hit from LJ's matrix-search service (dockervm, /_lj/search), which
/// indexes all history including encrypted chats.
class MessageSearchHit {
  final String roomId, eventId, sender, snippet;
  final DateTime time;
  MessageSearchHit.fromJson(Map<String, Object?> j)
    : roomId = j['room_id'] as String,
      eventId = j['event_id'] as String,
      sender = j['sender'] as String,
      snippet = j['snippet'] as String,
      time = DateTime.fromMillisecondsSinceEpoch(j['ts'] as int);
}

List<MessageSearchHit> parseMessageSearch(String body) => [
  for (final r in (jsonDecode(body)['results'] as List? ?? const []))
    MessageSearchHit.fromJson((r as Map).cast<String, Object?>()),
];

/// Empty list on any failure: message search is a bonus, never an error.
Future<List<MessageSearchHit>> searchMessages(
  Client client,
  String query, {
  int limit = 30,
}) async {
  final homeserver = client.homeserver;
  if (query.trim().length < 2 || homeserver == null) return [];
  try {
    final resp = await client.httpClient
        .get(
          homeserver
              .resolve('/_lj/search')
              .replace(queryParameters: {'q': query, 'limit': '$limit'}),
          headers: {'Authorization': 'Bearer ${client.accessToken}'},
        )
        .timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return [];
    return parseMessageSearch(utf8.decode(resp.bodyBytes));
  } catch (e) {
    Logs().w('Message search failed', e);
    return [];
  }
}

/// The service marks matches as [[word]]; turn them into bold spans.
List<TextSpan> snippetSpans(String snippet, TextStyle bold) {
  final spans = <TextSpan>[];
  var rest = snippet.replaceAll('\n', ' ');
  while (true) {
    final start = rest.indexOf('[[');
    final end = start < 0 ? -1 : rest.indexOf(']]', start);
    if (end < 0) break;
    if (start > 0) spans.add(TextSpan(text: rest.substring(0, start)));
    spans.add(TextSpan(text: rest.substring(start + 2, end), style: bold));
    rest = rest.substring(end + 2);
  }
  if (rest.isNotEmpty) spans.add(TextSpan(text: rest));
  return spans;
}
