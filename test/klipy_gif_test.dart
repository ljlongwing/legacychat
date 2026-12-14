import 'package:fluffychat/pages/chat/gif_picker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('KlipyGif parses previews/sends and skips ads', () {
    final gif = KlipyGif.fromJson({
      'type': 'gif',
      'title': 'Nice',
      'file': {
        'sm': {
          'webp': {'url': 'p.webp'},
        },
        'md': {
          'gif': {'url': 's.gif', 'width': 320, 'height': 240},
        },
      },
    })!;
    expect(
      [gif.previewUrl, gif.sendUrl, gif.width, gif.height],
      ['p.webp', 's.gif', 320, 240],
    );
    expect(KlipyGif.fromJson({'type': 'ad'}), isNull);
    expect(KlipyGif.fromJson({'title': 'no file'}), isNull);
  });
}
