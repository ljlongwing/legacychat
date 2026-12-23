import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:fluffychat/utils/failed_send_actions.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  failedPreviewTests();
  test('status event content maps to sent / delivered / failed', () {
    expect(
      BridgeSendStatus.fromContent({'status': 'SUCCESS'})!.state,
      BridgeSendState.sent,
    );
    expect(
      BridgeSendStatus.fromContent({
        'status': 'SUCCESS',
        'delivered_to_users': [],
      })!.state,
      BridgeSendState.sent,
    );
    expect(
      BridgeSendStatus.fromContent({
        'status': 'SUCCESS',
        'delivered_to_users': ['@gmessages_1.5:x'],
      })!.state,
      BridgeSendState.delivered,
    );
    final fail = BridgeSendStatus.fromContent({
      'status': 'FAIL_PERMANENT',
      'message': 'No signal',
    })!;
    expect(fail.state, BridgeSendState.failed);
    expect(fail.message, 'No signal');
    expect(fail.noAnswer, isFalse);
    expect(BridgeSendStatus.fromContent({'status': 'PENDING'}), isNull);
  });

  test('readersOf: everyone whose read point is at or after the message', () {
    final t = DateTime(2026, 12, 9, 12);
    final times = {'Ang': t, 'Jason': t.subtract(const Duration(minutes: 5))};
    expect(readersOf(times, t), ['Ang']);
    expect(readersOf(times, t.subtract(const Duration(hours: 1))), [
      'Ang',
      'Jason',
    ]);
    expect(readersOf(times, t.add(const Duration(seconds: 1))), isEmpty);
  });
}

void failedPreviewTests() {
  test('"phone isn\'t sending" shows until a text goes through', () async {
    final client = Client(
      'phone_not_sending',
      database: await MatrixSdkDatabase.init(
        'test3',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    final room = Room(id: RoomId('!r:x'), client: client);
    final now = DateTime(2026, 12, 22, 17);
    Event ev(String type, Map<String, Object?> content, int minutesAgo) =>
        Event(
          type: type,
          content: content,
          eventId: EventId('\$e$minutesAgo'),
          senderId: UserId('@phonesmsbot:x'),
          originServerTs: now.subtract(Duration(minutes: minutesAgo)),
          room: room,
        );
    Event silent(int ago) => ev(bridgeSendStatusType, {
      'status': 'FAIL_RETRIABLE',
      'reason': 'io.github.ljlongwing.phone_no_answer',
    }, ago);
    final sent = ev(bridgeSendStatusType, {'status': 'SUCCESS'}, 2);
    final incoming = ev(EventTypes.Message, {
      'msgtype': 'm.text',
      'body': 'hi',
    }, 1);

    expect(phoneNotSending([], now), isFalse);
    expect(phoneNotSending([incoming, silent(5)], now), isTrue);
    expect(phoneNotSending([sent, silent(5)], now), isFalse);
    expect(phoneNotSending([silent(90)], now), isFalse, reason: 'old news');

    // A reply sent on another network can't point at the original there.
    final reply = ev(EventTypes.Message, {
      'msgtype': 'm.text',
      'body': 'yes',
      'm.relates_to': {
        'm.in_reply_to': {'event_id': '\$x'},
      },
    }, 1);
    expect(contentForOtherChat(reply), {'msgtype': 'm.text', 'body': 'yes'});
  });

  test('chat list marks a failed send', () async {
    final client = Client(
      'failed_preview',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    final room = Room(id: RoomId('!r:x'), client: client);
    Event ev(String sender, Map<String, Object?> content, EventStatus status) =>
        Event(
          type: EventTypes.Message,
          content: content,
          eventId: EventId('\$e'),
          senderId: UserId(sender),
          originServerTs: DateTime(2026, 12, 22),
          room: room,
          status: status,
        );
    const me = '@me:x';
    final text = {'msgtype': 'm.text', 'body': 'hi'};
    expect(isFailedSendPreview(null, me), isFalse);
    expect(isFailedSendPreview(ev(me, text, EventStatus.synced), me), isFalse);
    expect(isFailedSendPreview(ev(me, text, EventStatus.error), me), isTrue);
    expect(
      isFailedSendPreview(
        ev('@telegrambot:x', {
          'msgtype': 'm.notice',
          'body':
              '\u26a0\ufe0f Your message was not bridged: Challenge required',
        }, EventStatus.synced),
        me,
      ),
      isTrue,
    );
    expect(
      isFailedSendPreview(ev('@bob:x', text, EventStatus.synced), me),
      isFalse,
    );
  });
}
