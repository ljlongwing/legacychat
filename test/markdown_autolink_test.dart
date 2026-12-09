import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/src/utils/markdown.dart';

void main() {
  test('autolinks keep existing percent escapes (upstream #3528)', () {
    expect(
      markdown('see https://x.org/s?id=CCC%20Cologne'),
      'see <a href="https://x.org/s?id=CCC%20Cologne">https://x.org/s?id=CCC%20Cologne</a>',
    );
    expect(
      markdown('see https://x.org/a b%20c?q=1&y=2'),
      contains('href="https://x.org/a"'),
    );
    expect(
      markdown('https://x.org/q?a=1&b=%7E'),
      '<a href="https://x.org/q?a=1&amp;b=%7E">https://x.org/q?a=1&amp;b=%7E</a>',
    );
    expect(
      markdown('[label](https://x.org/a%20b)'),
      '<a href="https://x.org/a%20b">label</a>',
    );
  });
}
