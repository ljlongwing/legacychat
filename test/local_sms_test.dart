import 'package:fluffychat/utils/local_sms.dart';
import 'package:flutter_test/flutter_test.dart';

LocalText text(String body, {bool inbound = true, int min = 0}) => LocalText(
  id: body,
  inbound: inbound,
  addresses: const ['8015550100'],
  from: '8015550100',
  body: body,
  ts: DateTime(2026, 12, 11, 10, min),
);

void main() {
  test('smsKey compares US numbers in any format', () {
    expect(smsKey('+1 (801) 555-0100'), '8015550100');
    expect(smsKey('18015550100'), '8015550100');
    expect(smsKey('72014'), '72014');
  });

  test('texts match chats by their numbers, own number dropped', () {
    const own = {'8015559999'};
    expect(textBelongsTo({'8015550100'}, ['+18015550100'], own), isTrue);
    expect(
      textBelongsTo(
        {'8015550100', '8015550101'},
        ['8015550100', '+18015550101', '8015559999'],
        own,
      ),
      isTrue,
    );
    // A group text doesn't land in the 1:1 chat with one of its members.
    expect(
      textBelongsTo({'8015550100'}, ['8015550100', '8015550101'], own),
      isFalse,
    );
    // Own number unknown: a group text may carry one extra (own) address.
    expect(
      textBelongsTo(
        {'8015550100', '8015550101'},
        ['8015550100', '8015550101', '8015559999'],
        {},
      ),
      isTrue,
    );
    expect(textBelongsTo({}, ['8015550100'], own), isFalse);
  });

  test('a bridged copy hides its phone text, once', () {
    final texts = [text('hi'), text('hi', min: 1), text('bye', inbound: false)];
    final bridged = [
      (body: ' hi ', fromMe: false, ts: DateTime(2026, 12, 11, 10, 2)),
      (body: 'bye', fromMe: false, ts: DateTime(2026, 12, 11, 10)),
    ];
    expect(unmatchedTexts(texts, bridged).map((t) => t.min), [1, 0]);
  });
}

extension on LocalText {
  int get min => ts.minute;
}
