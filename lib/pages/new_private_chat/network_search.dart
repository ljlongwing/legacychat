// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: find people on the bridged networks from the new-chat screen.
// Each bridge's provisioning API, via the add-on relay: its contact list
// (filtered here), else its own search, else a typed number/username that
// the bridge resolves when tapped.

import 'dart:async';

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:matrix/matrix.dart';

class ChatNetwork {
  final BridgeApi api;
  final String label;
  ChatNetwork(this.api, this.label);

  List<Map<String, dynamic>>? _contacts;
  bool _noContacts = false;
  bool _noSearch = false;
  Future<Map<String, dynamic>>? _capabilities;
  Future<String?>? _groupType;

  /// What the bridge says its network can do; empty for an older bridge or
  /// add-on that can't say.
  Future<Map<String, dynamic>> _loadCapabilities() =>
      _capabilities ??= () async {
        try {
          return await api.get('capabilities');
        } catch (_) {
          return const <String, dynamic>{};
        }
      }();

  /// The kind of group this network can create from a list of people and a
  /// name, or null if it can't (or needs more than that).
  Future<String?> groupType() => _groupType ??= () async {
    final types = (await _loadCapabilities())['group_creation'];
    if (types is! Map) return null;
    final type = pickGroupType(types.cast<String, dynamic>());
    final name = type == null ? null : types[type]['name'];
    if (name is Map) _groupName = name;
    return type;
  }();

  // What the network says about a group's name; known once groupType is.
  Map _groupName = const {};
  bool get groupNameAllowed =>
      _groupName['allowed'] == true || groupNameRequired;
  bool get groupNameRequired => _groupName['required'] == true;
  int? get groupNameMaxLength => switch (_groupName['max_length']) {
    final int max when max > 0 => max,
    _ => null,
  };

  static String? pickGroupType(Map<String, dynamic> types) {
    bool usable(dynamic spec) =>
        spec is Map &&
        spec['participants'] is Map &&
        spec['participants']['allowed'] == true &&
        !const [
          'username',
          'avatar',
          'topic',
          'parent',
        ].any((field) => spec[field] is Map && spec[field]['required'] == true);
    if (usable(types['group'])) return 'group';
    return types.keys.where((t) => usable(types[t])).firstOrNull;
  }

  /// A group chat with [people], who must all be hits on this network; waits
  /// until it has synced so it can be opened. [notAdded] counts the people the
  /// network refused to add (their privacy settings, say).
  Future<({String roomId, int notAdded})> createGroup(
    Client client,
    List<NetworkHit> people, {
    String name = '',
  }) async {
    final type = await groupType();
    if (type == null) throw Exception("$label can't start a group from here");
    final r = await api.post('create_group/$type', {
      'participants': [for (final p in people) await p.participantId()],
      if (groupNameAllowed && name.isNotEmpty) 'name': {'name': name},
    }, const Duration(seconds: 60));
    final roomId = r['mxid'] as String?;
    if (roomId == null) throw Exception('$label made no group');
    try {
      await waitForRoom(client, roomId);
    } on TimeoutException {
      // Not an ordinary failure: trying again would make a second group.
      throw '$label made the group, but it hasn\'t shown up here yet. '
          'Look for it in your chat list before trying again.';
    }
    return (
      roomId: roomId,
      notAdded: (r['failed_participants'] as Map?)?.length ?? 0,
    );
  }

  /// Bridges with a signed-in account, by display name.
  static Future<List<ChatNetwork>> load(Client client) async {
    final names = await BridgeApi.list(client);
    final all = await Future.wait(
      names.map((n) async {
        try {
          final api = BridgeApi(client, n);
          final who = await api.get('whoami');
          if ((who['logins'] as List?)?.isEmpty ?? true) return null;
          return ChatNetwork(
            api,
            who['network']?['displayname'] as String? ?? n,
          );
        } catch (_) {
          return null; // bridge down: leave it out
        }
      }),
    );
    return all.nonNulls.toList()..sort((a, b) => a.label.compareTo(b.label));
  }

  Future<List<NetworkHit>> search(String query) async {
    final q = query.trim();
    final hits = <NetworkHit>[];
    if (!_noContacts) {
      try {
        _contacts ??= ((await api.get('contacts'))['contacts'] as List? ?? [])
            .cast<Map<String, dynamic>>();
      } on BridgeException catch (e) {
        if (e.status != 404 && e.status != 501 && e.status != 400) rethrow;
        _noContacts = true;
      }
    }
    if (_contacts case final contacts?) {
      hits.addAll(
        contacts
            .where((c) => matches(c, q))
            .map((c) => NetworkHit.fromJson(this, c)),
      );
      hits.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    } else if (q.isNotEmpty && !_noSearch) {
      try {
        final r = await api.post('search_users', {'query': q});
        hits.addAll(
          (r['results'] as List? ?? const []).cast<Map<String, dynamic>>().map(
            (c) => NetworkHit.fromJson(this, c),
          ),
        );
      } on BridgeException catch (e) {
        if (e.status != 404 && e.status != 501 && e.status != 400) rethrow;
        _noSearch = true;
      }
    }
    // A typed number or username the lists don't have: the bridge looks it
    // up when tapped.
    if (looksLikeIdentifier(q, usernames: await _hasUsernames()) &&
        !hits.any((h) => h.detail == q)) {
      hits.add(NetworkHit(this, name: q, detail: 'Start a chat', id: q));
    }
    return hits;
  }

  /// Whether people here can be found by username. SMS has none: there a
  /// typed name is only a search. Assumed if the bridge doesn't say.
  Future<bool> _hasUsernames() async {
    final lookups = (await _loadCapabilities())['resolve_identifier'];
    return lookups is! Map || lookups['lookup_username'] != false;
  }

  static String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

  /// Name or number/username contains the query; numbers ignore formatting.
  static bool matches(Map c, String q) {
    if (q.isEmpty) return true;
    final lower = q.toLowerCase();
    if ('${c['name'] ?? ''}'.toLowerCase().contains(lower)) return true;
    final ids = (c['identifiers'] as List? ?? const []).map((i) => '$i');
    if (ids.any((i) => i.toLowerCase().contains(lower))) return true;
    final d = _digits(q);
    return d.length >= 3 && ids.any((i) => _digits(i).contains(d));
  }

  /// A phone number (3+ digits: there are short codes), an email address or,
  /// where the network has [usernames], a single-word username.
  static bool looksLikeIdentifier(String q, {bool usernames = true}) =>
      _digits(q).length >= 3 && RegExp(r'^[+\d\s().-]+$').hasMatch(q) ||
      usernames &&
          RegExp(r'^@?[\w.-]{3,}$').hasMatch(q) &&
          !q.startsWith('@') ||
      RegExp(r'^[^@\s]+@[^@\s]+\.\w+$').hasMatch(q);
}

class NetworkHit {
  final ChatNetwork network;
  final String name;
  final String detail;
  final String id;
  final Uri? avatar;
  final String? dmRoomId;

  /// The network's own ID for this person; unknown for a typed number.
  final String? userId;

  NetworkHit(
    this.network, {
    required this.name,
    required this.detail,
    required this.id,
    this.avatar,
    this.dmRoomId,
    this.userId,
  });

  /// A person already in a bridged chat, from their Matrix account there:
  /// "@phonesms_+15550100:server" is "+15550100" on the "phonesms" network.
  /// Null if the account isn't one of [network]'s.
  static NetworkHit? fromBridgedUser(ChatNetwork network, User user) {
    // The Meta bridge's accounts are named after the network it is set up for.
    final prefix = [
      network.api.name,
      if (network.api.name == 'meta') ...['facebook', 'messenger'],
    ].map((n) => '@${n}_').where(user.id.startsWith).firstOrNull;
    if (prefix == null) return null;
    final id = user.id.localpart
        .substring(prefix.length - 1)
        .replaceAllMapped(
          RegExp('=([0-9a-fA-F]{2})'),
          (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
        );
    return NetworkHit(
      network,
      name: user.calcDisplayname(),
      detail: id,
      id: id,
      userId: id,
      avatar: user.avatarUrl,
    );
  }

  /// The same person on the same network, however the hit was found.
  bool isSamePerson(NetworkHit other) =>
      network == other.network && (userId ?? id) == (other.userId ?? other.id);

  /// What a group is created with: the network's ID, looked up for a typed
  /// number.
  Future<String> participantId() async =>
      userId ??
      (await network.api.get(
            'resolve_identifier/${Uri.encodeComponent(id)}',
          ))['id']
          as String;

  factory NetworkHit.fromJson(ChatNetwork n, Map<String, dynamic> c) {
    final ids = (c['identifiers'] as List? ?? const []).map((i) => '$i');
    // tel:+1720… → +1720…; other schemes (username:x) keep the value.
    final shown = ids.map((i) => i.contains(':') ? i.split(':').last : i);
    return NetworkHit(
      n,
      name: c['name'] as String? ?? shown.firstOrNull ?? '${c['id']}',
      detail: shown.join(', '),
      // Phone numbers resolve on every bridge; else the network's own ID.
      id: shown.firstOrNull ?? '${c['id']}',
      avatar: Uri.tryParse(c['avatar_url'] as String? ?? ''),
      dmRoomId: c['dm_room_mxid'] as String?,
      userId: c['id'] as String?,
    );
  }

  /// The DM room, creating it on the network if needed; waits until it has
  /// synced so it can be opened.
  Future<String> openDm(Client client) async {
    var roomId = dmRoomId;
    if (roomId == null) {
      final r = await network.api.post(
        'create_dm/${Uri.encodeComponent(id)}',
        null,
        const Duration(seconds: 60),
      );
      roomId = r['dm_room_mxid'] as String?;
      if (roomId == null) throw Exception('${network.label} found no chat');
    }
    await waitForRoom(client, roomId);
    return roomId;
  }
}

Future<void> waitForRoom(Client client, String roomId) async {
  if (client.getRoomById(RoomId(roomId)) != null) return;
  await client
      .waitForRoomInSync(RoomId(roomId), join: true)
      .timeout(const Duration(seconds: 30));
}

/// Bridge ghosts ("@whatsapp_123…") in the Matrix user directory: they are
/// reached through their network instead.
bool isBridgeGhost(String userId) => RegExp(
  r'^@(gmessages|gvoice|linkedin|mattermost|meta|facebook|messenger|instagram|'
  r'slack|telegram|whatsapp|signal|discord|twitter|bluesky|phonesms)_',
).hasMatch(userId);
