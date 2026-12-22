import 'package:fluffychat/utils/read_aloud.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web addresses are read as the website only', () {
    expect(
      ReadAloud.speakableLinks('https://www.facebook.com/share/r/1EKjPxa6XL/'),
      'link to facebook.com',
    );
    expect(
      ReadAloud.speakableLinks(
        'look www.youtube.com/watch?v=x and http://a.b.org.',
      ),
      'look link to youtube.com and link to a.b.org.',
    );
    expect(ReadAloud.speakableLinks('no links here'), 'no links here');
  });
}
