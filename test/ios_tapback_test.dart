import 'package:fluffychat/utils/ios_tapback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses iPhone tapbacks', () {
    final img = parseIosTapback('Laughed at an image')!;
    expect(img.emoji, '😂');
    expect(img.media, 'image');
    final txt = parseIosTapback('Loved “see you at 6”')!;
    expect(txt.emoji, '❤️');
    expect(txt.quote, 'see you at 6');
    expect(parseIosTapback('Emphasized "ok…"')!.quote, 'ok…');
    expect(parseIosTapback('Reacted 🎉 to “yay”')!.emoji, '🎉');
    expect(parseIosTapback('Liked a video')!.media, 'video');
    expect(parseIosTapback('I loved that movie'), isNull);
    expect(parseIosTapback('Laughed at the dog'), isNull);
    final g = parseIosTapback('😆 to “https://example.com/r/1/”')!;
    expect(g.emoji, '😆');
    expect(g.quote, 'https://example.com/r/1/');
    expect(parseIosTapback('❤️ to "Me too LJ"')!.emoji, '❤️');
    expect(parseIosTapback('😀 to you too'), isNull);
    expect(parseIosTapback('Talk to “Bob”'), isNull);
  });
}
