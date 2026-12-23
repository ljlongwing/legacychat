// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: chats on different networks that are the same person, shown as
/// one chat, optionally under a name of the user's choice.
class MergedGroup {
  final List<String> rooms;
  final String? name;

  const MergedGroup(this.rooms, [this.name]);

  /// Accepts the first format too: a bare list of room ids.
  static MergedGroup? fromJson(Object? json) => switch (json) {
    List() => MergedGroup(json.whereType<String>().toList()),
    Map() => MergedGroup(
      (json['rooms'] as List? ?? const []).whereType<String>().toList(),
      json['name'] is String && (json['name'] as String).isNotEmpty
          ? json['name'] as String
          : null,
    ),
    _ => null,
  };

  Map<String, Object?> toJson() => {'rooms': rooms, 'name': ?name};

  /// [groups] with the group holding any of [oldIds] replaced by [newIds].
  /// A chat moved in from another group leaves that group; groups left with
  /// fewer than two chats are dropped.
  static List<MergedGroup> replace(
    List<MergedGroup> groups,
    List<String> oldIds,
    List<String> newIds,
    String? name,
  ) => [
    for (final g in groups)
      if (!g.rooms.any(oldIds.contains))
        MergedGroup(
          g.rooms.where((id) => !newIds.contains(id)).toList(),
          g.name,
        ),
    if (newIds.length > 1) MergedGroup(newIds, name),
  ].where((g) => g.rooms.length > 1).toList();
}

/// Groups live in account data so every device shares them.
extension MergedContacts on Client {
  static const accountDataType = 'tech.mylegacy.merged_contacts';

  List<MergedGroup> get mergedGroups => [
    for (final json
        in accountData[accountDataType]?.content.tryGetList<Object?>(
              'groups',
            ) ??
            const [])
      ?MergedGroup.fromJson(json),
  ];

  MergedGroup? mergedGroupOf(String roomId) =>
      mergedGroups.firstWhereOrNull((g) => g.rooms.contains(roomId));

  /// The joined rooms merged with [roomId], not including that room.
  /// Only rooms still joined: a left or deleted room stays in the saved group,
  /// and acting on it (pin, mark unread) fails with "No permission".
  List<Room> mergedWith(String roomId) => [
    for (final id in mergedGroupOf(roomId)?.rooms ?? const <String>[])
      if (id != roomId)
        if (getRoomById(RoomId(id)) case final r?
            when r.membership == Membership.join)
          r,
  ];

  /// The name the user gave the merged contact [roomId] belongs to.
  String? mergedName(String roomId) => mergedGroupOf(roomId)?.name;

  /// Merges [roomId] and [others], and any groups they were already in.
  Future<void> mergeRooms(String roomId, List<String> others) {
    final ids = {roomId, ...others};
    final groups = mergedGroups;
    final touched = groups.where((g) => g.rooms.any(ids.contains)).toList();
    groups.removeWhere(touched.contains);
    groups.add(
      MergedGroup(
        {...touched.expand((g) => g.rooms), ...ids}.toList(),
        touched.map((g) => g.name).nonNulls.firstOrNull,
      ),
    );
    return _saveMergedGroups(groups);
  }

  /// Sets the members and name of the merged contact holding [oldIds]
  /// (empty for a new one). An empty [name] goes back to the chat's own name.
  Future<void> setMergedGroup(
    List<String> oldIds,
    List<String> newIds,
    String name,
  ) => _saveMergedGroups(
    MergedGroup.replace(
      mergedGroups,
      oldIds,
      newIds,
      name.trim().isEmpty ? null : name.trim(),
    ),
  );

  Future<void> _saveMergedGroups(List<MergedGroup> groups) =>
      setAccountData(userID!, accountDataType, {
        'groups': [for (final g in groups) g.toJson()],
      });
}

/// The other side's newest message across a merged contact's chats, each
/// newest first. Edits, reactions and bridge notices aren't someone writing.
Event? newestIncoming(Iterable<List<Event>> chats, String? ownUserId) => chats
    .map(
      (events) => events.firstWhereOrNull(
        (e) =>
            const {
              EventTypes.Message,
              EventTypes.Encrypted,
              EventTypes.Sticker,
            }.contains(e.type) &&
            e.senderId != ownUserId &&
            e.messageType != MessageTypes.Notice &&
            e.relationshipType != RelationshipTypes.edit,
      ),
    )
    .nonNulls
    .fold(
      null,
      (a, b) => a == null || b.originServerTs.isAfter(a.originServerTs) ? b : a,
    );

extension MergedRoomName on Room {
  /// The merged contact's chosen name, else the room's own name.
  String mergedDisplayname(MatrixLocalizations i18n) =>
      client.mergedName(id) ?? getLocalizedDisplayname(i18n);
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
      final present = group.rooms.map((id) => byId[id]).nonNulls.toList();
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

/// LJ fork: a free-text note about a person, kept on each of their chats
/// (per-room account data) so it survives merging and unmerging.
const contactNoteKey = 'tech.mylegacy.note';

/// LJ fork: how read aloud should say this person's name ("Pronounce as").
const contactPronounceKey = 'tech.mylegacy.pronounce';

extension ContactNote on Room {
  /// The "Pronounce as" of this chat's person: the first set across a merge.
  String get contactPronounce => [this, ...client.mergedWith(id)]
      .map(
        (r) =>
            r.roomAccountData[contactPronounceKey]?.content.tryGet<String>(
              'text',
            ) ??
            '',
      )
      .firstWhere((n) => n.isNotEmpty, orElse: () => '');

  String get ownContactNote =>
      roomAccountData[contactNoteKey]?.content.tryGet<String>('text') ?? '';

  /// The note of this chat's person: the first one set across a merge.
  String get contactNote => [this, ...client.mergedWith(id)]
      .map((r) => r.ownContactNote)
      .firstWhere((n) => n.isNotEmpty, orElse: () => '');
}
