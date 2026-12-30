import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/notifications/cancel_notifications_on_sync.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

class _Notifications implements FlutterLocalNotificationsPlugin {
  final cancelled = <int>[];

  @override
  Future<void> cancel({required int id, String? tag}) async =>
      cancelled.add(id);

  @override
  dynamic noSuchMethod(Invocation call) =>
      throw StateError('Unexpected ${call.memberName}');
}

const _other = '@other:example.org';

Map<String, Object?> _event(DateTime at, {String? stateKey}) => {
  'type': stateKey == null ? 'm.room.encrypted' : 'm.room.member',
  'content': <String, Object?>{
    'membership': ?(stateKey == null ? null : 'join'),
  },
  'event_id': '\$e',
  'sender': _other,
  'state_key': ?stateKey,
  'origin_server_ts': at.millisecondsSinceEpoch,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Client client;
  setUp(() async {
    client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    client.rooms.clear();
    FakeMatrixApi.calledEndpoints.clear();
  });

  SyncUpdate sync(
    Map<String, Map<String, Object?>?> hidden, {
    int unread = 0,
  }) => SyncUpdate(
    nextBatch: '',
    rooms: RoomsUpdate(
      join: {
        for (final MapEntry(:key, :value) in hidden.entries)
          RoomId(key): JoinedRoomUpdate(
            accountData: [
              if (value != null)
                BasicEvent(type: 'im.fluffychat.hide', content: value),
            ],
            unreadNotifications: UnreadNotificationCounts(
              notificationCount: unread,
            ),
            timeline: TimelineUpdate(
              events: [MatrixEvent.fromJson(_event(DateTime(2026)))],
            ),
          ),
      },
    ),
  );

  Iterable<String> receipts() => FakeMatrixApi.calledEndpoints.keys.where(
    (e) => e.contains('/read_markers') || e.contains('/receipt/'),
  );

  test('blocking or archiving a chat clears its notification', () async {
    const blocked = '!blocked:example.org', archived = '!archived:example.org';
    const plain = '!plain:example.org';
    final update = sync({
      blocked: {'blocked': true},
      archived: {'archived_at': DateTime.now().millisecondsSinceEpoch},
      plain: {},
    });
    await client.handleSync(update);
    final plugin = _Notifications();
    await cancelNotificationsOnSync(
      update,
      client,
      await lookupL10n(const Locale('en')),
      plugin,
    );
    expect(
      plugin.cancelled,
      unorderedEquals([
        for (final id in [blocked, archived])
          '${client.clientName}_$id'.hashCode,
      ]),
    );
  });

  test(
    'a blocked chat is marked read, so other devices clear it too',
    () async {
      await client.handleSync(
        sync({
          '!spam:example.org': {'blocked': true},
        }, unread: 2),
      );
      FakeMatrixApi.calledEndpoints.clear();
      markHiddenArchivedRoomsRead(client);
      await pumpEventQueue();
      expect(receipts(), hasLength(1));
    },
  );

  for (final (name, id, event, marked) in [
    ('a first message just in stays unread', 'new', _event(DateTime.now()), 0),
    ('old history is marked read', 'old', _event(DateTime(2026)), 1),
    (
      'an empty new chat is marked read',
      'empty',
      _event(DateTime.now(), stateKey: _other),
      1,
    ),
  ]) {
    test(name, () async {
      FakeMatrixApi
              .currentApi!
              .api['GET']!['/client/v3/rooms/!$id%3Aexample.org/messages?dir=b&limit=1'] =
          (_) => {
            'start': 'a',
            'chunk': [event],
          };
      await client.handleSync(sync({'!$id:example.org': null}));
      FakeMatrixApi.calledEndpoints.clear();
      markHiddenArchivedRoomsRead(client);
      await pumpEventQueue();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        FakeMatrixApi.calledEndpoints.keys,
        contains(contains('/messages?dir=b&limit=1')),
      );
      expect(receipts(), hasLength(marked));
    });
  }
}
