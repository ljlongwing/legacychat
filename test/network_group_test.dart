// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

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
            'name': {'allowed': true, 'required': true},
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
