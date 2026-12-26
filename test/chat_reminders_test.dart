import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/scheduled_messages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

class _Notifications implements FlutterLocalNotificationsPlugin {
  final cancelled = <int>[];

  @override
  Future<List<ActiveNotification>> getActiveNotifications() async => const [
    ActiveNotification(id: 1, groupKey: 'some client'),
    ActiveNotification(id: 2, groupKey: reminderGroupKey),
  ];

  @override
  Future<void> cancel({required int id, String? tag}) async =>
      cancelled.add(id);

  // Anything else, cancelAll above all, fails the test.
  @override
  dynamic noSuchMethod(Invocation call) =>
      throw StateError('Unexpected ${call.memberName}');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a note to yourself pops up; one to others does not', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    final now = DateTime.now();
    JoinedRoomUpdate chat(int members) => JoinedRoomUpdate(
      summary: RoomSummary.fromJson({
        'm.joined_member_count': members,
        'm.invited_member_count': 0,
      }),
      accountData: [
        BasicEvent(
          type: ScheduledMessages.accountDataType,
          content: {
            'items': [
              for (final (i, minutes) in [-5, 10, 20].indexed)
                ScheduledMessage(
                  'delay$members-$i',
                  'note $i',
                  now.add(Duration(minutes: minutes)),
                ).toJson(),
            ],
          },
        ),
      ],
    );
    final self = RoomId('!self:fakeServer.notExisting');
    await client.handleSync(
      SyncUpdate(
        nextBatch: '',
        rooms: RoomsUpdate(
          join: {self: chat(1), RoomId('!two:fakeServer.notExisting'): chat(2)},
        ),
      ),
    );
    final l10n = await lookupL10n(const Locale('en'));

    final nudges = pendingNudges(client, l10n, now);
    expect(nudges.map((n) => n.body), ['note 1', 'note 2']);
    expect(nudges.map((n) => n.room.id).toSet(), {self});
    expect(nudges.map((n) => n.key).toSet(), hasLength(2));

    await AppSettings.appLockOn.setItem(true);
    addTearDown(() => AppSettings.appLockOn.setItem(false));
    for (final n in pendingNudges(client, l10n, now)) {
      expect('${n.title} ${n.body}', isNot(contains('note ')));
    }
  });

  test('reading everything elsewhere keeps the reminders', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    final plugin = _Notifications();
    await pushHelper(
      PushNotification.fromJson({
        'counts': {'unread': 0},
        'devices': <Object?>[],
      }),
      clients: [client],
      l10n: await lookupL10n(const Locale('en')),
      flutterLocalNotificationsPlugin: plugin,
    );
    expect(plugin.cancelled, [1]);
  });
}
