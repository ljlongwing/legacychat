import 'package:fluffychat/utils/highlight_terms.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('searchTerms splits like the service', () {
    expect(searchTerms('Tool box-3.1'), ['tool', 'box', '3', '1']);
    expect(searchTerms(null), isEmpty);
  });

  test('highlightRanges: whole words by prefix, case-insensitive, merged', () {
    const text = 'Get the APLRemedyToolbox and a toolbox, not stool.';
    expect(highlightRanges(text, ['tool']), [
      (31, 38),
    ]); // not inside stool/APLRemedy…
    expect(highlightRanges(text, ['aplremedy']), [(8, 24)]);
    expect(highlightRanges('ab abc', ['ab', 'abc']), [(0, 2), (3, 6)]);
    expect(highlightRanges('nothing', ['x']), isEmpty);
  });
}
