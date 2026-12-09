import 'package:fluffychat/pages/chat/events/message_copy_menu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('messageLinks finds plain and formatted links, trims punctuation', () {
    expect(messageLinks('no links here', null), isEmpty);
    expect(messageLinks('see https://a.com/x?y=1. and (https://b.org)', null), [
      'https://a.com/x?y=1',
      'https://b.org',
    ]);
    expect(
      messageLinks(
        'click here https://a.com',
        '<a href="https://slack.com/l?u=1&amp;v=2">click here</a> https://a.com',
      ),
      ['https://a.com', 'https://slack.com/l?u=1&v=2'],
    );
    expect(messageLinks('<https://r.com/A-3.1.zip>', null), [
      'https://r.com/A-3.1.zip',
    ]);
  });

  test('copyText drops markdown autolink brackets only', () {
    expect(
      copyText('get <https://r.com/A-3.1.zip> now, a<b> c'),
      'get https://r.com/A-3.1.zip now, a<b> c',
    );
  });
}
