// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

extension RoomBridgeExtension on Room {
  /// Network name ("Telegram", "Slack", ...) from the room's MSC2346
  /// `m.bridge` state, or null for rooms that aren't bridged.
  String? get bridgeProtocolName {
    final bridges = states['m.bridge']?.values ?? const <StrippedStateEvent>[];
    for (final bridge in bridges) {
      final name = bridge.content
          .tryGetMap<String, Object?>('protocol')
          ?.tryGet<String>('displayname');
      if (name != null && name.isNotEmpty) return name;
    }
    return null;
  }
}
