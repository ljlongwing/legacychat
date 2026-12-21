import 'package:fluffychat/utils/outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    final room = Room(id: RoomId('!r:x'), client: client);
    final now = DateTime(2026, 12, 12, 12);
    Event ev(String id, EventStatus status, Duration ago, [String? sender]) =>
        Event(
          content: {'msgtype': 'm.text', 'body': id},
          type: EventTypes.Message,
          eventId: EventId(id),
          senderId: UserId(sender ?? '@lj:x'),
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

  test(
    'offline read marker: read on the device at once, queued for later',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      Outbox.init(store);
      // No homeserver set: the request fails the way it does with no connection.
      final client = Client(
        'outbox_read_test',
        database: await MatrixSdkDatabase.init(
          'outbox_read_test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
          sqfliteFactory: databaseFactoryFfi,
        ),
      );
      client.userID = UserId('@lj:x');
      await client.handleSync(
        SyncUpdate(
          nextBatch: '',
          rooms: RoomsUpdate(
            join: {
              '!r:x': JoinedRoomUpdate(
                timeline: TimelineUpdate(
                  events: [
                    MatrixEvent(
                      type: EventTypes.Message,
                      content: {'msgtype': 'm.text', 'body': 'hi'},
                      eventId: EventId(r'$last'),
                      senderId: UserId('@ang:x'),
                      originServerTs: DateTime.now(),
                    ),
                  ],
                ),
                unreadNotifications: UnreadNotificationCounts(
                  notificationCount: 3,
                  highlightCount: 0,
                ),
              ),
            },
          ),
        ),
      );
      final room = client.getRoomById(RoomId('!r:x'))!;
      expect(room.isUnread, isTrue);

      await room.setReadMarker(
        EventId(r'$last'),
        mRead: r'$last',
        public: false,
      );

      expect(room.notificationCount, 0);
      expect(room.fullyRead, r'$last');
      expect(room.hasNewMessages, isFalse);
      expect(
        store.getString('io.github.ljlongwing.pending_read_markers'),
        contains(r'outbox_read_test|!r:x'),
      );
    },
  );
}
