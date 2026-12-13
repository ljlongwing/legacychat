import 'package:fluffychat/utils/outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('resends own failed events from the last 24 h, oldest first', () async {
    final client = Client(
      'outbox_test',
      database: await MatrixSdkDatabase.init(
        'outbox_test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    final room = Room(id: '!r:x', client: client);
    final now = DateTime(2026, 12, 12, 12);
    Event ev(String id, EventStatus status, Duration ago, [String? sender]) =>
        Event(
          content: {'msgtype': 'm.text', 'body': id},
          type: EventTypes.Message,
          eventId: id,
          senderId: sender ?? '@lj:x',
          originServerTs: now.subtract(ago),
          room: room,
          status: status,
        );
    final pending = [
      ev('newest', EventStatus.error, const Duration(minutes: 1)),
      ev('sending', EventStatus.sending, const Duration(minutes: 2)),
      ev('other', EventStatus.error, const Duration(minutes: 3), '@ang:x'),
      ev('older', EventStatus.error, const Duration(hours: 5)),
      ev('stale', EventStatus.error, const Duration(hours: 25)),
    ];
    expect(Outbox.toResend(pending, '@lj:x', now).map((e) => e.eventId), [
      'older',
      'newest',
    ]);
  });
}
