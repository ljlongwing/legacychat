// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'package:fluffychat/utils/group_member_search.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('a name finds the groups that person is in', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    client.rooms.clear();

    Event state(Room room, String type, String key, Map<String, Object?> c) =>
        Event(
          type: type,
          content: c,
          eventId: EventId('\$$type$key${room.id}'),
          senderId: UserId('@x:example.org'),
          stateKey: key,
          originServerTs: DateTime(2026, 12, 26),
          room: room,
        );
    Room room(String id, String name, Map<String, String> members) {
      final room = Room(
        id: RoomId('!$id:example.org'),
        client: client,
        summary: RoomSummary.fromJson({
          'm.joined_member_count': members.length,
          'm.invited_member_count': 0,
        }),
      );
      room.setState(state(room, EventTypes.RoomName, '', {'name': name}));
      members.forEach(
        (user, display) => room.setState(
          state(room, EventTypes.RoomMember, user, {
            'membership': 'join',
            'displayname': display,
          }),
        ),
      );
      client.rooms.add(room);
      return room;
    }

    const alice = '@alice:example.org';
    const bob = '@bob:example.org';
    const bot = '@bot:example.org';
    final hikers = room('hikers', 'Hikers', {
      client.userID!: 'Me Myself',
      alice: 'Alice Smith',
      bot: 'Bridge bot',
    });
    hikers.setState(state(hikers, 'm.bridge', 'x', {'bridgebot': bot}));
    final alicesParty = room('party', "Alice's party", {bob: 'Bob'});
    final dm = room('dm', 'A. Smith', {alice: 'Alice Smith'});
    final dm2 = room('dm2', 'A. Smith (work)', {});
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        alice: [dm.id, dm2.id],
      },
    );
    client.accountData[MergedContacts.accountDataType] = BasicEvent(
      type: MergedContacts.accountDataType,
      content: {
        'groups': [
          {
            'rooms': [dm.id, dm2.id],
            'name': 'Sis',
          },
        ],
      },
    );

    List<Room> search(String s) =>
        client.searchChats(client.rooms, s, const MatrixDefaultLocalizations());
    expect(search('alice'), [alicesParty, hikers]); // name matches first
    expect(search('sis'), [dm, dm2, hikers]); // the user's own name for her
    expect(search('myself'), isEmpty); // not every group I'm in
    expect(search('bridge bot'), isEmpty);
    hikers.setState(
      state(hikers, EventTypes.RoomMember, alice, {
        'membership': 'leave',
        'displayname': 'Alice Smith',
      }),
    );
    expect(search('alice'), [alicesParty]); // she left
  });

  test('members of a group never opened here are loaded and kept', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    client.rooms.clear();
    final room = Room(id: RoomId('!localpart:server.abc'), client: client);
    client.rooms.add(room);
    expect(room.getParticipants(), isEmpty);

    var progress = 0;
    await client.loadGroupMembers(() => progress++);

    expect(progress, 1);
    expect(room.getParticipants(), isNotEmpty);
    expect(await client.database.getUsers(room), isNotEmpty);
  });
}
