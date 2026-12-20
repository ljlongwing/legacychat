// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: one-to-one chats on different networks that look like the same
// person (same phone number, or same name), offered as a one-tap merge.

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:matrix/matrix.dart';

const _dismissedType = 'io.github.ljlongwing.dismissed_merges';

String _key(List<Room> rooms) =>
    (rooms.map((r) => r.id).toList()..sort()).join(',');

extension MergeSuggestions on Client {
  Set<String> get _dismissed =>
      (accountData[_dismissedType]?.content['keys'] as List?)
          ?.whereType<String>()
          .toSet() ??
      const {};

  /// Groups of unmerged direct chats that look like one person on 2+ networks.
  List<List<Room>> get mergeSuggestions {
    final byKey = <String, List<Room>>{};
    for (final r in rooms) {
      if (!r.isDirectChat || r.membership != Membership.join) continue;
      if (mergedGroupOf(r.id) != null) continue;
      final number = dialableNumberFor(r.directChatMatrixID);
      final name = r.getLocalizedDisplayname().trim().toLowerCase();
      for (final k in [
        if (number != null) 'n:${number.replaceAll(RegExp(r'\D'), '')}',
        if (name.length > 2 && !isPhoneNumberName(name)) 'a:$name',
      ]) {
        byKey.putIfAbsent(k, () => []).add(r);
      }
    }
    final seen = <String>{};
    final dismissed = _dismissed;
    return [
      for (final group in byKey.values)
        if (group.length > 1 &&
            group.map((r) => r.bridgeProtocolName).toSet().length ==
                group.length &&
            seen.add(_key(group)) &&
            !dismissed.contains(_key(group)))
          group,
    ];
  }

  Future<void> dismissMergeSuggestion(List<Room> group) =>
      setAccountData(userID!, _dismissedType, {
        'keys': [..._dismissed, _key(group)],
      });
}
