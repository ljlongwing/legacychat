// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('merged chats show once, as the most recently active one', () async {
    final client = Client(
      'merged_contacts_test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    Room room(String id, int day) {
      final room = Room(id: RoomId(id), client: client);
      room.setState(
        Event(
          type: EventTypes.RoomCreate,
          content: {},
          eventId: EventId('\$create$id'),
          senderId: UserId('@me:example.org'),
          stateKey: '',
          originServerTs: DateTime(2026, 12, day),
          room: room,
        ),
      );
      return room;
    }

    final telegram = room('!tg:example.org', 1);
    final facebook = room('!fb:example.org', 5);
    final slack = room('!sl:example.org', 3);
    final other = room('!other:example.org', 2);
    client.rooms.addAll([telegram, facebook, slack, other]);
    client.accountData[MergedContacts.accountDataType] = BasicEvent(
      type: MergedContacts.accountDataType,
      content: {
        'groups': [
          [telegram.id, facebook.id, slack.id],
        ],
      },
    );

    expect(client.mergedWith(telegram.id), [facebook, slack]);
    expect(client.mergedWith(other.id), isEmpty);
    expect(client.rooms.collapseMerged(), [facebook, other]);
    // A filter that leaves out the newest chat still shows the person once.
    expect([telegram, slack, other].collapseMerged(), [slack, other]);

    // "Pronounce as" set on one chat of a merged person counts for all.
    slack.roomAccountData[contactPronounceKey] = BasicEvent(
      type: contactPronounceKey,
      content: {'text': 'Shee-oh-bahn'},
    );
    expect(telegram.contactPronounce, 'Shee-oh-bahn');
    expect(other.contactPronounce, '');
  });

  test('editing a merged contact adds, removes and moves chats', () {
    List<List<String>> rooms(List<MergedGroup> gs) => [
      for (final g in gs) g.rooms,
    ];
    final groups = [
      const MergedGroup(['a', 'b', 'c'], 'Ang'),
      const MergedGroup(['x', 'y', 'z']),
      const MergedGroup(['p', 'q']),
    ];

    // Remove one, add a free chat, and take one from another group.
    final edited = MergedGroup.replace(
      groups,
      ['a', 'b', 'c'],
      ['a', 'c', 'new', 'x'],
      'Ang L',
    );
    expect(rooms(edited), [
      ['y', 'z'],
      ['p', 'q'],
      ['a', 'c', 'new', 'x'],
    ]);
    expect(edited.last.name, 'Ang L');

    // A group left with one chat, and an edit down to one chat, both go away.
    expect(rooms(MergedGroup.replace(groups, ['p', 'q'], ['p', 'x'], null)), [
      ['a', 'b', 'c'],
      ['y', 'z'],
      ['p', 'x'],
    ]);
    expect(rooms(MergedGroup.replace(groups, ['a', 'b', 'c'], ['a'], null)), [
      ['x', 'y', 'z'],
      ['p', 'q'],
    ]);
  });
}
