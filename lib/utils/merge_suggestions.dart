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
final _cache = Expando<({Object key, DateTime at, List<List<Room>> value})>();

String _key(List<Room> rooms) =>
    (rooms.map((r) => r.id).toList()..sort()).join(',');

extension MergeSuggestions on Client {
  Set<String> get _dismissed =>
      (accountData[_dismissedType]?.content['keys'] as List?)
          ?.whereType<String>()
          .toSet() ??
      const {};

  /// Groups of unmerged direct chats that look like one person on 2+ networks.
  /// Cached: the chat list asks on every rebuild, and this walks every chat.
  List<List<Room>> get mergeSuggestions {
    final key = (
      rooms.length,
      accountData[MergedContacts.accountDataType],
      accountData[_dismissedType],
    );
    final cached = _cache[this];
    if (cached != null &&
        cached.key == key &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
      return cached.value;
    }
    final value = _computeSuggestions();
    _cache[this] = (key: key, at: DateTime.now(), value: value);
    return value;
  }

  List<List<Room>> _computeSuggestions() {
    final byKey = <String, List<Room>>{};
    final merged = {for (final g in mergedGroups) ...g.rooms};
    for (final r in rooms) {
      if (!r.isDirectChat || r.membership != Membership.join) continue;
      if (merged.contains(r.id)) continue;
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
