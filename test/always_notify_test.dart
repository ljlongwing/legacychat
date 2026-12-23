// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/quiet_hours.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Client extends Client {
  _Client(super.clientName, {required super.database});

  @override
  UserId get userID => UserId('@me:example.org');
}

void main() {
  test('Always notify and own sounds cover a merged contact', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = _Client(
      'always notify test',
      database: await MatrixSdkDatabase.init(
        'always_notify_test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    Room room(String id) =>
        Room(id: RoomId(id), client: client, membership: Membership.join);
    final sms = room('!sms:example.org');
    final slack = room('!slack:example.org');
    final other = room('!other:example.org');
    client.rooms.addAll([sms, slack, other]);
    void put(String type, Map<String, Object?> content) =>
        client.accountData[type] = BasicEvent(type: type, content: content);
    put(MergedContacts.accountDataType, {
      'groups': [
        [sms.id, slack.id],
      ],
    });
    put(AlwaysNotify.accountDataType, {
      'rooms': [sms.id],
    });
    expect(sms.alwaysNotify, true);
    expect(slack.alwaysNotify, true, reason: 'merged with an always chat');
    expect(other.alwaysNotify, false);
    expect(client.alwaysNotifyChats, hasLength(1), reason: 'merged = once');

    // "Only pinned chats" keeps unpinned chats quiet, except always ones.
    await AppSettings.favoritesOnly.setItem(true);
    Event message(Room room) => Event(
      type: EventTypes.Message,
      content: {'msgtype': 'm.text', 'body': 'hi'},
      eventId: EventId('\$e'),
      senderId: UserId('@them:example.org'),
      originServerTs: DateTime.now(),
      room: room,
    );
    expect(quietNow(client, message(slack)), false);
    expect(quietNow(client, message(other)), true);

    await NetworkSounds.setWindowsSound(sms.id, 'mail');
    expect(NetworkSounds.windowsChatSoundOf(slack), 'mail');
    expect(NetworkSounds.windowsChatSoundOf(other), 'default');
  });
}
