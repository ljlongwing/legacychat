// ignore_for_file: implementation_imports
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/utils/html_to_text.dart';

void main() {
  test('web addresses are read as the website only', () {
    expect(
      ReadAloud.speakableLinks('https://www.facebook.com/share/r/1EKjPxa6XL/'),
      'link to facebook dot com',
    );
    expect(
      ReadAloud.speakableLinks(
        'look www.youtube.com/watch?v=x and http://a.b.org.',
      ),
      'look link to youtube dot com and link to a dot b dot org.',
    );
    expect(ReadAloud.speakableLinks('no links here'), 'no links here');
  });

  test('a link in a formatted message is not announced twice', () {
    final text = HtmlToText.convert(
      'see <a href="https://a.org/x">https://a.org/x</a>',
    );
    expect(text, 'see https://a.org/x');
    expect(ReadAloud.speakableLinks(text), 'see link to a dot org');
  });

  test("a picture's icon is not read, typed emoji are", () {
    String say(String type, String body) => ReadAloud.withoutIcon(type, body);
    expect(
      say(MessageTypes.Image, '🖼️ Person at Front door'),
      'Person at Front door',
    );
    expect(say(MessageTypes.Image, '🖼️ ❤️ you'), '❤️ you');
    expect(say(MessageTypes.File, '📁 Bob sent a file'), 'Bob sent a file');
    expect(say(MessageTypes.Image, '2 cats'), '2 cats');
    expect(say(MessageTypes.Text, '❤️ you'), '❤️ you');
  });

  test('Pronounce as is also used inside the message', () {
    String say(String body, [String display = 'Robert (AC) Rivera']) =>
        ReadAloud.sayName(body, display, 'Bob');
    expect(say('Robert (AC) Rivera reacted with ❤️'), 'Bob reacted with ❤️');
    expect(
      say('🖼️ Robert (AC) Rivera sent a picture'),
      '🖼️ Bob sent a picture',
    );
    // Name just said: not again, unless they typed it.
    String after(String body, String typed) =>
        ReadAloud.sayName(body, 'Robert', 'Bob', typed: typed);
    expect(after('Robert reacted with ❤️', ''), 'reacted with ❤️');
    expect(after('🖼️ Robert sent a picture', 'a.jpg'), '🖼️ sent a picture');
    expect(after('Robert here', 'Robert here'), 'Bob here');
    // Someone called Ang: other words stay as they are.
    expect(say('Angry birds', 'Ang'), 'Angry birds');
    expect(say('running late', 'Ang'), 'running late');
  });
}
