// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
