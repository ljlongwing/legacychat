import 'package:flutter_test/flutter_test.dart';

import 'package:fluffychat/pages/chat/events/link_preview.dart';

void main() {
  test('firstUrl finds the link and drops trailing punctuation', () {
    expect(
      LinkPreview.firstUrl('see https://ex.com/a?b=1.'),
      'https://ex.com/a?b=1',
    );
    expect(LinkPreview.firstUrl('(http://ex.com)!'), 'http://ex.com');
    expect(LinkPreview.firstUrl('HTTPS://Ex.com/x y'), 'HTTPS://Ex.com/x');
    expect(LinkPreview.firstUrl('no link here ex.com'), null);
  });
}
