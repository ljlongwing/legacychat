// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('number-named SMS ghost takes the DM room\'s contact name', () async {
    final client = Client(
      'sms_ghost_name_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    const ghost = '@phonesms_+17195550100:example.org';
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        ghost: ['!dm:example.org'],
      },
    );
    final room = Room(id: RoomId('!dm:example.org'), client: client);
    void member(String id, String name) => room.setState(
      StrippedStateEvent(
        type: EventTypes.RoomMember,
        stateKey: id,
        senderId: UserId(id),
        content: {'membership': 'join', 'displayname': name},
      ),
    );
    member(ghost, '+17195550100');
    member('@bot:example.org', '+17195550111'); // not the DM partner
    String name(String id) =>
        room.unsafeGetUserFromMemoryOrFallback(UserId(id)).calcDisplayname();

    expect(name(ghost), '+17195550100'); // no contact name yet
    room.setState(
      StrippedStateEvent(
        type: EventTypes.RoomName,
        stateKey: '',
        senderId: UserId('@bot:example.org'),
        content: {'name': 'LJ Longwing'},
      ),
    );
    expect(name(ghost), 'LJ Longwing');
    expect(name('@bot:example.org'), '+17195550111');
    member(ghost, 'Real Name'); // a real profile name wins
    expect(name(ghost), 'Real Name');
  });
}
