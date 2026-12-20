import 'package:fluffychat/utils/private_search/private_search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// One message search result (see PrivateSearch).
class MessageSearchHit {
  final String roomId, eventId, sender, snippet;
  final DateTime time;

  /// LJ fork: for the "Has link" search filter (the snippet may cut it off).
  final bool hasLink;
  MessageSearchHit({
    required this.roomId,
    required this.eventId,
    required this.sender,
    required this.snippet,
    required this.time,
    this.hasLink = false,
  });
}

final _link = RegExp(
  r'https?://|www\.|\b[\w-]+\.(com|net|org|io|co|us|me|app|gov|edu|ly)\b',
  caseSensitive: false,
);
bool looksLikeLink(String text) => _link.hasMatch(text);

/// Empty list on any failure: message search is a bonus, never an error.
Future<List<MessageSearchHit>> searchMessages(
  Client client,
  String query, {
  int limit = 60,
}) => PrivateSearch.of(client).search(query, limit: limit);

/// Matches are marked as [[word]]; turn them into bold spans.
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
