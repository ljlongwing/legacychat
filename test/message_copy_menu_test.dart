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
  });
}
