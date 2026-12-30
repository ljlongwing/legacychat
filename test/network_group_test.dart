// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// Tests set up rooms through matrix SDK internals.
// ignore_for_file: invalid_use_of_internal_member

import 'dart:convert';

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  group('pickGroupType', () {
    test('prefers a plain group', () {
      expect(
        ChatNetwork.pickGroupType({
          'channel': {
            'participants': {'allowed': true},
          },
          'group': {
            'participants': {'allowed': true, 'required': true},
          },
        }),
        'group',
      );
    });

    test('skips kinds that need more than people', () {
      expect(
        ChatNetwork.pickGroupType({
          'group': {
            'username': {'allowed': true, 'required': true},
            'participants': {'allowed': true},
          },
          'channel': {
            'participants': {'allowed': false},
          },
          'broadcast': {
            'participants': {'allowed': true},
          },
        }),
        'broadcast',
      );
    });

    test('is null when the network makes no groups', () {
      expect(ChatNetwork.pickGroupType({}), isNull);
    });
  });

  // As Signal, WhatsApp and Google Voice describe their groups.
  for (final (label, spec, sent) in [
    ('needs a name', {'allowed': true, 'required': true, 'max_length': 32}, 1),
    ('may have a name', {'allowed': true}, 1),
    ('has no names', {'allowed': false}, 0),
  ]) {
    test('a group on a network that $label', () async {
      final client = await prepareTestClient(loggedIn: true);
      await client.abortSync();
      client.rooms.add(Room(id: RoomId('!new:example.org'), client: client));
      Map? body;
      client.httpClient = MockClient((request) async {
        if (request.url.path.endsWith('/capabilities')) {
          return Response(
            jsonEncode({
              'group_creation': {
                'group': {
                  'name': spec,
                  'participants': {'allowed': true, 'required': true},
                },
              },
            }),
            200,
          );
        }
        expect(request.url.path, endsWith('/v3/create_group/group'));
        body = jsonDecode(request.body) as Map;
        return Response(
          jsonEncode({
            'mxid': '!new:example.org',
            'failed_participants': {'2': <String, Object?>{}},
          }),
          200,
        );
      });
      final network = ChatNetwork(BridgeApi(client, 'x'), 'X');
      NetworkHit person(String id) =>
          NetworkHit(network, name: id, detail: id, id: id, userId: id);
      final made = await network.createGroup(client, [
        person('1'),
        person('2'),
      ], name: 'Hikers');
      expect(made, (roomId: '!new:example.org', notAdded: 1));
      expect(network.groupNameRequired, spec['required'] == true);
      expect(network.groupNameMaxLength, spec['max_length']);
      expect(body, {
        'participants': ['1', '2'],
        if (sent == 1) 'name': {'name': 'Hikers'},
      });
    });
  }

  test('people can only be added by a new group where invites fail', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    Room room(String id, Map<String, Object?>? features) {
      final room = Room(id: RoomId('!$id:example.org'), client: client);
      if (features != null) {
        room.setState(
          Event(
            type: 'com.beeper.room_features',
            content: features,
            eventId: EventId('\$$id'),
            senderId: UserId('@bot:example.org'),
            stateKey: 'x',
            originServerTs: DateTime(2026),
            room: room,
          ),
        );
      }
      return room;
    }

    Map<String, Object?> invite(int level) => {
      'member_actions': {'invite': level},
    };
    expect(room('matrix', null).networkRefusesInvites, false);
    expect(room('rcs', invite(2)).networkRefusesInvites, false);
    expect(room('refused', invite(-2)).networkRefusesInvites, true);
    // Google Messages says nothing about invites for SMS groups.
    final sms = {'max_text_length': 1600};
    expect(room('sms', sms).networkRefusesInvites, true);
    final dm = room('dm', sms);
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        '@a:example.org': [dm.id],
      },
    );
    expect(dm.networkRefusesInvites, false);
  });

  test('someone in a bridged chat is recognised on their network', () async {
    final client = await prepareTestClient();
    final room = Room(id: RoomId('!r:example.org'), client: client);
    String? id(String bridge, String user) => NetworkHit.fromBridgedUser(
      ChatNetwork(BridgeApi(client, bridge), bridge),
      User(UserId(user), room: room),
    )?.id;
    expect(id('gmessages', '@gmessages_1.23:example.org'), '1.23');
    expect(id('phonesms', '@phonesms_=2b15550100:example.org'), '+15550100');
    expect(id('meta', '@facebook_42:example.org'), '42');
    expect(id('signal', '@facebook_42:example.org'), isNull);
  });

  test('a contact is added to a group by the network\'s own ID', () async {
    final network = ChatNetwork(
      BridgeApi(await prepareTestClient(), 'phonesms'),
      'Texts',
    );
    final hit = NetworkHit.fromJson(network, {
      'id': '+19165550100',
      'name': 'Dana',
      'identifiers': ['tel:+19165550100'],
    });
    expect(await hit.participantId(), '+19165550100');
  });

  group('a typed name', () {
    // What the bridge answers; capabilities is null for one that can't say.
    Future<List<String>> found(
      String query, {
      Map<String, Object?>? capabilities,
    }) async {
      final client = await prepareTestClient(loggedIn: true);
      client.httpClient = MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/contacts')) {
          return Response(
            jsonEncode({
              'contacts': [
                {
                  'id': '+19165550100',
                  'name': 'Dana',
                  'identifiers': ['tel:+19165550100'],
                },
              ],
            }),
            200,
          );
        }
        if (path.endsWith('/capabilities') && capabilities != null) {
          return Response(jsonEncode(capabilities), 200);
        }
        return Response('{"error": "no such call"}', 404);
      });
      final network = ChatNetwork(BridgeApi(client, 'phonesms'), 'Texts');
      return [for (final hit in await network.search(query)) hit.id];
    }

    const sms = {
      'resolve_identifier': {'lookup_phone': true, 'lookup_username': false},
    };

    test('is not offered as a username where there are none', () async {
      expect(await found('dana', capabilities: sms), ['+19165550100']);
      expect(await found('erin', capabilities: sms), isEmpty);
    });

    test('is still offered where there are usernames', () async {
      const networkWithUsernames = {
        'resolve_identifier': {'lookup_username': true},
      };
      expect(await found('erin', capabilities: networkWithUsernames), ['erin']);
    });

    test('is still offered if the bridge does not say', () async {
      expect(await found('erin'), ['erin']);
    });

    test('does not keep numbers and email addresses out', () async {
      for (final typed in ['916 555 0142', '72345', 'carol@example.com']) {
        expect(await found(typed, capabilities: sms), [typed]);
      }
    });
  });
}
