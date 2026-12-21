// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/code_senders.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('short-code chats are promotions unless they send codes', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = Client(
      'promo_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    Room dm(String id, String name) {
      final ghost = '@sms_$name:example.org';
      client.accountData['m.direct'] = BasicEvent(
        type: 'm.direct',
        content: {
          ...?client.accountData['m.direct']?.content,
          ghost: [id],
        },
      );
      return Room(id: RoomId(id), client: client)..setState(
        StrippedStateEvent(
          type: EventTypes.RoomName,
          stateKey: '',
          senderId: UserId(ghost),
          content: {'name': name},
        ),
      );
    }

    void last(Room r, String body) => r.lastEvent = Event(
      type: EventTypes.Message,
      content: {'msgtype': 'm.text', 'body': body},
      senderId: UserId('@x:example.org'),
      eventId: EventId('\$${r.id}'),
      originServerTs: DateTime.now(),
      room: r,
    );

    final sale = dm('!sale:example.org', '43306');
    last(sale, 'Current Catalog: Our Sale sneak peek');
    final code = dm('!code:example.org', '72975');
    last(code, 'PayPal: 881727 is your security code');
    final person = dm('!p:example.org', '+17195550100');
    last(person, 'hi');

    expect(sale.isPromotionSender, isTrue);
    expect(code.isPromotionSender, isFalse); // the codes folder has it
    expect(person.isPromotionSender, isFalse);
    await sale.setNotPromotionSender();
    expect(sale.isPromotionSender, isFalse);
  });
}
