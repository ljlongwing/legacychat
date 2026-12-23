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

  test('reactions sent as text are never shown from the phone', () {
    expect(
      unmatchedTexts([text('😆 to "As the elder statesman"')], []),
      isEmpty,
    );
  });

  test('own reaction stored by the phone as an emoji text is not shown', () {
    final at = text('🤓', inbound: false, min: 31).ts;
    final reacted = [at.subtract(const Duration(seconds: 1))];
    expect(
      unmatchedTexts(
        [text('🤓', inbound: false, min: 31)],
        [],
        ownReactions: reacted,
      ),
      isEmpty,
    );
    // Not near a reaction, received, or not just emoji: still shown.
    expect(
      unmatchedTexts([text('🤓', inbound: false, min: 31)], []),
      hasLength(1),
    );
    expect(
      unmatchedTexts([text('🤓', min: 31)], [], ownReactions: reacted),
      hasLength(1),
    );
    expect(
      unmatchedTexts(
        [text('12', inbound: false, min: 31)],
        [],
        ownReactions: reacted,
      ),
      hasLength(1),
    );
  });

  test('an offline-text notification belongs to its own chat only', () {
    const friend = {'3035550100'};
    expect(offlineTextIsFor('sms:3035550100', friend, group: false), isTrue);
    expect(offlineTextIsFor('sms:3035550101', friend, group: false), isFalse);
    expect(offlineTextIsFor('sms:3035550100', friend, group: true), isFalse);
    expect(
      offlineTextIsFor('smsgroup:3035550100', friend, group: true),
      isTrue,
    );
    expect(
      offlineTextIsFor('smsgroup:3035550100', friend, group: false),
      isFalse,
    );
    expect(offlineTextIsFor('smsgroup:', friend, group: true), isTrue);
    expect(offlineTextIsFor('sms:', friend, group: false), isFalse);
    expect(offlineTextIsFor(null, friend, group: false), isFalse);
  });

  test('matching stays fast in a large chat (runs on every redraw)', () {
    // Offline: 300 phone texts, none bridged yet, 10,000 loaded messages.
    final texts = [for (var i = 0; i < 300; i++) text('offline $i')];
    final bridged = [
      for (var i = 0; i < 10000; i++)
        (body: 'msg $i', fromMe: i.isEven, ts: DateTime(2026, 12, 11, 10)),
    ];
    final watch = Stopwatch()..start();
    expect(unmatchedTexts(texts, bridged), hasLength(300));
    // Was ~3 million regex passes; now one per message.
    expect(watch.elapsedMilliseconds, lessThan(500));
  });
}

extension on LocalText {
  int get min => ts.minute;
}
