import 'package:fluffychat/utils/snippets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const s = {'addr': '123 Main St'};
  test('expands ;name followed by a space', () {
    expect(expandSnippet(';addr ', s), '123 Main St ');
    expect(expandSnippet('I live at ;addr ', s), 'I live at 123 Main St ');
    expect(expandSnippet(';ADDR ', s), '123 Main St ');
  });
  test('leaves other text alone', () {
    expect(expandSnippet(';addr', s), null); // no space yet
    expect(expandSnippet('a;addr ', s), null); // mid-word
    expect(expandSnippet(';nope ', s), null);
  });
}
