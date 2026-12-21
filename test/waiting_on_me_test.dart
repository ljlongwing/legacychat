// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/utils/waiting_on_me.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Client client;
  final now = DateTime(2026, 12, 14, 12);
  setUpAll(() async {
    client = Client(
      'waiting_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        '@a:x': ['!dm:x'],
      },
    );
  });

  Room room(String id, {required String sender, required Duration ago}) {
    final r = Room(id: RoomId(id), client: client);
    r.lastEvent = Event(
      content: {'msgtype': 'm.text', 'body': 'hi'},
      type: EventTypes.Message,
      eventId: EventId('\$e'),
      senderId: UserId(sender),
      originServerTs: now.subtract(ago),
      room: r,
    );
    return r;
  }

  test('their old message in a DM is waiting', () {
    expect(
      isWaitingOnMe(
        room('!dm:x', sender: '@a:x', ago: const Duration(hours: 3)),
        now,
      ),
      true,
    );
  });
  test('recent, or a group, is not', () {
    expect(
      isWaitingOnMe(
        room('!dm:x', sender: '@a:x', ago: const Duration(minutes: 5)),
        now,
      ),
      false,
    );
    expect(
      isWaitingOnMe(
        room('!group:x', sender: '@a:x', ago: const Duration(hours: 3)),
        now,
      ),
      false,
    );
  });
}
