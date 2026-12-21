// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: find people on the bridged networks from the new-chat screen.
// Each bridge's provisioning API, via the add-on relay: its contact list
// (filtered here), else its own search, else a typed number/username that
// the bridge resolves when tapped.

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:matrix/matrix.dart';

class ChatNetwork {
  final BridgeApi api;
  final String label;
  ChatNetwork(this.api, this.label);

  List<Map<String, dynamic>>? _contacts;
  bool _noContacts = false;
  bool _noSearch = false;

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
    if (looksLikeIdentifier(q) && !hits.any((h) => h.detail == q)) {
      hits.add(NetworkHit(this, name: q, detail: 'Start a chat', id: q));
    }
    return hits;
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

  /// A phone number (7+ digits) or a single-word username.
  static bool looksLikeIdentifier(String q) =>
      _digits(q).length >= 7 && RegExp(r'^[+\d\s().-]+$').hasMatch(q) ||
      RegExp(r'^@?[\w.-]{3,}$').hasMatch(q) && !q.startsWith('@') ||
      RegExp(r'^[^@\s]+@[^@\s]+\.\w+$').hasMatch(q);
}

class NetworkHit {
  final ChatNetwork network;
  final String name;
  final String detail;
  final String id;
  final Uri? avatar;
  final String? dmRoomId;

  NetworkHit(
    this.network, {
    required this.name,
    required this.detail,
    required this.id,
    this.avatar,
    this.dmRoomId,
  });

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
    if (client.getRoomById(RoomId(roomId)) == null) {
      await client
          .waitForRoomInSync(RoomId(roomId), join: true)
          .timeout(const Duration(seconds: 30));
    }
    return roomId;
  }
}

/// Bridge ghosts ("@whatsapp_123…") in the Matrix user directory: they are
/// reached through their network instead.
bool isBridgeGhost(String userId) => RegExp(
  r'^@(gmessages|gvoice|linkedin|mattermost|meta|facebook|messenger|instagram|'
  r'slack|telegram|whatsapp|signal|discord|twitter|bluesky)_',
).hasMatch(userId);
