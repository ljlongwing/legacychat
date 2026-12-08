// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: chats on different networks that are the same person, shown as
/// one chat. Kept in account data so every device shares the same groups.
extension MergedContacts on Client {
  static const accountDataType = 'tech.mylegacy.merged_contacts';

  List<List<String>> get mergedGroups => [
    for (final group
        in accountData[accountDataType]?.content.tryGetList<Object?>(
              'groups',
            ) ??
            const [])
      if (group is List) group.whereType<String>().toList(),
  ];

  /// The joined rooms merged with [roomId], not including that room.
  List<Room> mergedWith(String roomId) {
    final group = mergedGroups.firstWhereOrNull((g) => g.contains(roomId));
    if (group == null) return const [];
    return [
      for (final id in group)
        if (id != roomId) ?getRoomById(id),
    ];
  }

  Future<void> mergeRooms(String a, String b) {
    final groups = mergedGroups;
    final groupA = groups.firstWhereOrNull((g) => g.contains(a)) ?? [a];
    final groupB = groups.firstWhereOrNull((g) => g.contains(b)) ?? [b];
    groups.removeWhere((g) => g.contains(a) || g.contains(b));
    groups.add({...groupA, ...groupB}.toList());
    return _saveMergedGroups(groups);
  }

  Future<void> unmergeGroup(String roomId) =>
      _saveMergedGroups(mergedGroups..removeWhere((g) => g.contains(roomId)));

  Future<void> _saveMergedGroups(List<List<String>> groups) =>
      setAccountData(userID!, accountDataType, {'groups': groups});
}

extension MergedRoomList on List<Room> {
  /// Keeps one room per merged group: the most recently active one that is
  /// in this list, so every filter shows the person once.
  List<Room> collapseMerged() {
    if (isEmpty) return this;
    final groups = first.client.mergedGroups;
    if (groups.isEmpty) return this;
    final byId = {for (final room in this) room.id: room};
    final hidden = <String>{};
    for (final group in groups) {
      final present = group.map((id) => byId[id]).nonNulls.toList();
      if (present.length < 2) continue;
      final keep = present.reduce(
        (a, b) => b.latestEventReceivedTime.isAfter(a.latestEventReceivedTime)
            ? b
            : a,
      );
      hidden.addAll(present.where((r) => r != keep).map((r) => r.id));
    }
    return where((room) => !hidden.contains(room.id)).toList();
  }
}
