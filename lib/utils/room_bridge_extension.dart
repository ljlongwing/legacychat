// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

extension RoomBridgeExtension on Room {
  /// Network name ("Telegram", "Slack", ...) from the room's MSC2346
  /// `m.bridge` state, or null for rooms that aren't bridged.
  String? get bridgeProtocolName {
    // uk.half-shot.bridge is the older copy of the same content; it is loaded
    // with the room's full state even when m.bridge was cached before it
    // became a preloaded type.
    final bridges = [
      ...?states['m.bridge']?.values,
      ...?states['uk.half-shot.bridge']?.values,
    ];
    for (final bridge in bridges) {
      final name = bridge.content
          .tryGetMap<String, Object?>('protocol')
          ?.tryGet<String>('displayname');
      if (name != null && name.isNotEmpty) return name;
    }
    // LJ fork: a direct chat with someone on another Matrix server (no
    // bridge) is named after that server, e.g. a Beeper account.
    final other = directChatMatrixID?.domain;
    if (other != null && other != client.userID?.domain) {
      return other == 'beeper.com' || other.endsWith('.beeper.com')
          ? 'Beeper'
          : 'Matrix ($other)';
    }
    return null;
  }

  /// LJ fork: a short network name: "Google Messages (SMS)" → "SMS",
  /// "Facebook Messenger" → "Facebook".
  String get shortNetworkName {
    final name = bridgeProtocolName;
    if (name == null) return 'Chat';
    final paren = RegExp(r'\(([^)]{1,6})\)').firstMatch(name)?.group(1);
    return paren ?? name.split(' ').first;
  }

  /// LJ fork: joined + invited members, not counting the bridge bot (bridges
  /// keep their bot in every portal, so it isn't a person in the chat).
  int get peopleCount {
    final count =
        (summary.mJoinedMemberCount ?? 0) + (summary.mInvitedMemberCount ?? 0);
    return bridgeBotIds.isNotEmpty && count > 1 ? count - 1 : count;
  }

  /// LJ fork: the bridge bot account(s) of this room (MSC2346 `bridgebot`).
  Set<String> get bridgeBotIds => {
    for (final e in [
      ...?states['m.bridge']?.values,
      ...?states['uk.half-shot.bridge']?.values,
    ])
      ?e.content.tryGet<String>('bridgebot'),
  };
}
