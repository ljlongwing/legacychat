import 'package:fluffychat/utils/bridge_send_status.dart';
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
