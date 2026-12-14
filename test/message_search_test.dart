import 'package:fluffychat/utils/message_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('snippet markers become bold spans', () {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final spans = snippetSpans('a [[b]] c [[d]]', bold);
    expect(spans.map((s) => s.text), ['a ', 'b', ' c ', 'd']);
    expect(spans[1].style, bold);
    expect(snippetSpans('plain', bold).single.text, 'plain');
  });
}
