// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: chats from numbers not in the phone's contacts (the bridge names
// them by number) fold into one "Unknown senders" row. Replying, or "Known"
// in the folder, takes a chat out for good. Kept in account data so every
// device agrees.

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:matrix/matrix.dart';

const _knownType = 'io.github.ljlongwing.known_numbers';
final _phoneName = RegExp(r'^\+?\d{7,15}$');

/// "(555) 123-4567", "+1 555 123 4567" → true; short codes, names → false.
bool isPhoneNumberName(String name) =>
    _phoneName.hasMatch(name.replaceAll(RegExp(r'[\s().-]'), ''));

extension UnknownSenderList on Client {
  /// The unknown senders among [rooms], reading account data once (the
  /// chat list asks on every rebuild, for ~1000 chats).
  List<Room> unknownSenders(List<Room> rooms) {
    final known =
        (accountData[_knownType]?.content['rooms'] as List?)
            ?.whereType<String>()
            .toSet() ??
        const {};
    final merged = {for (final g in mergedGroups) ...g.rooms};
    return [
      for (final r in rooms)
        if (r.isDirectChat &&
            !known.contains(r.id) &&
            !merged.contains(r.id) &&
            r.tags.isEmpty &&
            r.lastEvent != null &&
            r.lastEvent!.senderId != userID &&
            isPhoneNumberName(r.getLocalizedDisplayname()))
          r,
    ];
  }
}

extension UnknownSenders on Room {
  Set<String> get _known =>
      (client.accountData[_knownType]?.content['rooms'] as List?)
          ?.whereType<String>()
          .toSet() ??
      const {};

  bool get isUnknownSender {
    if (!isDirectChat || _known.contains(id)) return false;
    if (client.mergedGroupOf(id) != null || tags.isNotEmpty) return false;
    final last = lastEvent;
    if (last == null || last.senderId == client.userID) return false;
    return isPhoneNumberName(getLocalizedDisplayname());
  }

  Future<void> setKnownSender() async {
    if (_known.contains(id)) return;
    await client.setAccountData(client.userID!, _knownType, {
      'rooms': [..._known, id],
    });
  }
}
