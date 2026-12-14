// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Client client;
  setUpAll(() async {
    // No login/encryption needed: only room account data and timestamps.
    client = Client(
      'room_hide_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
  });

  Room roomWith({Map<String, Object?>? hide, int? lastTs}) {
    final room = Room(id: '!r:example.org', client: client);
    if (hide != null) {
      room.roomAccountData['im.fluffychat.hide'] = BasicEvent(
        type: 'im.fluffychat.hide',
        content: hide,
      );
    }
    if (lastTs != null) {
      room.lastEvent = Event(
        content: {'msgtype': 'm.text', 'body': 'hi'},
        type: EventTypes.Message,
        eventId: '\$e',
        senderId: '@a:example.org',
        originServerTs: DateTime.fromMillisecondsSinceEpoch(lastTs),
        room: room,
      );
    }
    return room;
  }

  test('plain room is visible', () {
    final room = roomWith(lastTs: 1000);
    expect(room.isInboxArchived, false);
    expect(room.isBlocked, false);
    expect(room.isHiddenFromInbox, false);
  });

  test('archived room stays hidden until a newer message', () {
    expect(
      roomWith(hide: {'archived_at': 1000}, lastTs: 1000).isInboxArchived,
      true,
    );
    // backfilled history has old timestamps: still archived
    expect(
      roomWith(hide: {'archived_at': 1000}, lastTs: 500).isInboxArchived,
      true,
    );
    // a new message brings it back
    final back = roomWith(hide: {'archived_at': 1000}, lastTs: 1001);
    expect(back.isInboxArchived, false);
    expect(back.isHiddenFromInbox, false);
  });

  test('blocked room is hidden regardless of new messages', () {
    final room = roomWith(hide: {'blocked': true}, lastTs: 999999);
    expect(room.isBlocked, true);
    expect(room.isHiddenFromInbox, true);
  });

  test('old events are not notified', () {
    Event at(DateTime ts) => Event(
      content: {'msgtype': 'm.text', 'body': 'hi'},
      type: EventTypes.Message,
      eventId: '\$e',
      senderId: '@a:example.org',
      originServerTs: ts,
      room: roomWith(),
    );
    expect(isTooOldToNotify(at(DateTime.now())), false);
    expect(
      isTooOldToNotify(at(DateTime.now().subtract(const Duration(hours: 2)))),
      true,
    );
  });

  test('snooze choices land in the future at sensible times', () {
    final wed = DateTime(2026, 12, 16, 22, 30); // a Wednesday night
    final c = {for (final (l, t) in snoozeChoices(wed)) l: t};
    expect(c['1 hour'], DateTime(2026, 12, 16, 23, 30));
    expect(c['Tomorrow 8 AM'], DateTime(2026, 12, 17, 8));
    expect(c['Monday 8 AM'], DateTime(2026, 12, 21, 8));
    // on a Monday, "Monday" means next week
    final mon = {
      for (final (l, t) in snoozeChoices(DateTime(2026, 12, 21, 9))) l: t,
    };
    expect(mon['Monday 8 AM'], DateTime(2026, 12, 28, 8));
  });

  test('snoozed room is archived with a wake time', () {
    final room = roomWith(
      hide: {'archived_at': 1000, 'snooze_until': 5000},
      lastTs: 1000,
    );
    expect(room.isInboxArchived, true);
    expect(room.snoozeUntil, DateTime.fromMillisecondsSinceEpoch(5000));
  });

  test('old-message cutoff 0 notifies everything', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    Event at(Duration ago) => Event(
      content: {'msgtype': 'm.text', 'body': 'hi'},
      type: EventTypes.Message,
      eventId: '\$e',
      senderId: '@a:example.org',
      originServerTs: DateTime.now().subtract(ago),
      room: roomWith(),
    );
    expect(isTooOldToNotify(at(const Duration(hours: 2))), true);
    await AppSettings.oldNotifyCutoff.setItem(0);
    expect(isTooOldToNotify(at(const Duration(days: 3))), false);
    await AppSettings.oldNotifyCutoff.setItem(360);
    expect(isTooOldToNotify(at(const Duration(hours: 2))), false);
  });
}
