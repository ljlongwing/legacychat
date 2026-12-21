// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('unnamed group name skips the bridge bot and has no prefix', () async {
    final client = Client(
      'room_name_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    final room = Room(
      id: RoomId('!g:example.org'),
      client: client,
      summary: RoomSummary.fromJson({
        'm.heroes': [
          '@bot:example.org',
          '@angie:example.org',
          '@heather:example.org',
        ],
      }),
    );
    expect(room.getLocalizedDisplayname(), contains('Bot'));
    room.setState(
      StrippedStateEvent(
        type: 'm.bridge',
        stateKey: 'example.org/net',
        senderId: UserId('@bot:example.org'),
        content: {'bridgebot': '@bot:example.org'},
      ),
    );
    expect(room.getLocalizedDisplayname(), 'Angie, Heather');
  });
}
