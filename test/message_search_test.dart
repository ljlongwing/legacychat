import 'package:fluffychat/utils/message_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('parses service results', () {
    final hits = parseMessageSearch(
      '{"results":[{"room_id":"!r:x","event_id":"\$e","sender":"@a:x",'
      '"ts":1700000000000,"snippet":"get [[toolbox]] here"}]}',
    );
    expect(hits.single.roomId, '!r:x');
    expect(hits.single.time.millisecondsSinceEpoch, 1700000000000);
    expect(parseMessageSearch('{"results":[]}'), isEmpty);
  });

  test('snippet markers become bold spans', () {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final spans = snippetSpans('a [[b]] c [[d]]', bold);
    expect(spans.map((s) => s.text), ['a ', 'b', ' c ', 'd']);
    expect(spans[1].style, bold);
    expect(snippetSpans('plain', bold).single.text, 'plain');
  });
}
