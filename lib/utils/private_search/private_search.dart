// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/utils/message_search.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/private_search/search_tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: private message search. This device indexes the messages it can
/// decrypt and sends only keyed tokens + message IDs to the server add-on
/// (/_lj/bindex); searches send tokens too, and results are decrypted and
/// checked here. The server never sees message text or the key.
class PrivateSearch {
  PrivateSearch._(this.client);
  final Client client;

  static final _all = <Client, PrivateSearch>{};
  static PrivateSearch of(Client client) =>
      _all[client] ??= PrivateSearch._(client);

  /// What Settings shows about the index on this device.
  final status = ValueNotifier<String>('Not offered by this server');

  List<int>? _key;
  String? _fp;
  bool _starting = false;
  StreamSubscription? _live;
  final _queue = <String, Map<String, Object?>>{};
  final _removed = <String>{};
  Timer? _flush;
  int _entries = 0;
  int _roomsDone = 0, _roomsTotal = 0;
  bool _backfilling = false;

  bool get ready => _key != null;

  Future<Object?> _call(String path, [Object? body]) async {
    final uri = client.homeserver!.resolve('/_lj/bindex/$path');
    final headers = {
      'Authorization': 'Bearer ${client.accessToken}',
      'Content-Type': 'application/json',
    };
    final resp = await (body == null
        ? client.httpClient.get(uri, headers: headers)
        : client.httpClient.post(
            uri,
            headers: headers,
            body: jsonEncode(body),
          ));
    if (resp.statusCode != 200) {
      throw Exception('bindex $path: ${resp.statusCode}');
    }
    return jsonDecode(utf8.decode(resp.bodyBytes));
  }

  /// Called after each sync once the server says it offers the index; does
  /// its work once, or again later if the key wasn't available yet.
  Future<void> start() async {
    if (ready || _starting) return;
    _starting = true;
    try {
      final secret = await client.encryption?.ssss.getCached(
        EventTypes.MegolmBackup,
      );
      if (secret == null) {
        status.value = 'Waiting for this device to unlock your key backup';
        return;
      }
      final key = SearchTokens.keyFromBackupSecret(secret);
      final fp = SearchTokens.fingerprint(key);
      final st = (await _call('status')) as Map;
      if (st['key_fp'] != fp) {
        // New key (or first use): an index built with another key is useless.
        await _call('reset', {'key_fp': fp});
        st['entries'] = 0;
        st['progress'] = {};
      }
      _key = key;
      _fp = fp;
      _entries = (st['entries'] as num?)?.toInt() ?? 0;
      _live = client.onTimelineEvent.stream.listen(_onLive);
      _show();
      // shortcut: only desktops catch up on history (phones index new
      // messages only); two desktops may repeat each other's catch-up work.
      if (PlatformInfos.isDesktop) {
        unawaited(_backfill((st['progress'] as Map?) ?? {}));
      }
    } catch (e, s) {
      Logs().w('[PrivateSearch] start failed', e, s);
      status.value = "Couldn't reach the search index; will retry";
    } finally {
      _starting = false;
    }
  }

  void _show() {
    final n = _entries.toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => ',',
    );
    status.value = _backfilling
        ? '$n messages indexed · catching up on history ($_roomsDone of $_roomsTotal chats)'
        : '$n messages indexed';
  }

  /// Index entry for a decrypted message, or null if there's nothing to index.
  Map<String, Object?>? _item(Event e) {
    final key = _key;
    if (key == null || e.type != EventTypes.Message || e.redacted) return null;
    var id = e.eventId;
    String text;
    final newContent = e.content.tryGetMap<String, Object?>('m.new_content');
    if (e.relationshipType == RelationshipTypes.edit &&
        e.relationshipEventId != null &&
        newContent != null) {
      // shortcut: an edit replaces the original's tokens, but results are
      // checked against the original text, so text only in the edit may not show.
      id = e.relationshipEventId!;
      text = newContent.tryGet<String>('body') ?? '';
    } else {
      text = e.calcUnlocalizedBody(hideReply: true, hideEdit: true);
    }
    if (!id.startsWith(r'$')) return null;
    final pieces = SearchTokens.indexPieces(text);
    if (pieces.isEmpty) return null;
    return {
      'room_id': e.room.id,
      'event_id': id,
      'ts': e.originServerTs.millisecondsSinceEpoch,
      'tokens': SearchTokens.tokens(key, pieces.take(4000)),
    };
  }

  void _onLive(Event e) {
    if (e.type == EventTypes.Redaction && e.redacts != null) {
      _removed.add(e.redacts!);
    } else {
      final item = _item(e);
      if (item == null) return;
      _queue[item['event_id'] as String] = item;
    }
    _flush ??= Timer(const Duration(seconds: 5), _send);
  }

  Future<void> _send() async {
    _flush = null;
    final items = _queue.values.toList();
    final removed = _removed.toList();
    _queue.clear();
    _removed.clear();
    try {
      for (var i = 0; i < items.length; i += 200) {
        await _call('add', {
          'key_fp': _fp,
          'items': items.sublist(i, (i + 200).clamp(0, items.length)),
        });
      }
      if (removed.isNotEmpty) await _call('remove', {'event_ids': removed});
      _entries += items.length;
      _show();
    } catch (e) {
      Logs().w('[PrivateSearch] upload failed, will retry', e);
      for (final it in items) {
        _queue.putIfAbsent(it['event_id'] as String, () => it);
      }
      _removed.addAll(removed);
      _flush ??= Timer(const Duration(minutes: 1), _send);
    }
  }

  static final _historyFilter = jsonEncode({
    'types': [EventTypes.Message, EventTypes.Encrypted],
  });

  /// Walks every joined chat's history backwards, newest chats first, sharing
  /// its position with the user's other devices through the server.
  Future<void> _backfill(Map progress) async {
    if (_backfilling) return;
    _backfilling = true;
    final rooms =
        client.rooms.where((r) => r.membership == Membership.join).toList()
          ..sort(
            (a, b) =>
                b.latestEventReceivedTime.compareTo(a.latestEventReceivedTime),
          );
    _roomsTotal = rooms.length;
    _roomsDone = 0;
    _show();
    try {
      for (final room in rooms) {
        final p = progress[room.id] as Map?;
        if (p?['done'] == true) {
          _roomsDone++;
          continue;
        }
        var from = p?['token'] as String?;
        if (from != null && from.isEmpty) from = null;
        while (true) {
          final resp = await client.getRoomEvents(
            room.id,
            Direction.b,
            from: from,
            limit: 100,
            filter: _historyFilter,
          );
          final items = <Map<String, Object?>>[];
          for (final m in resp.chunk) {
            var e = Event.fromMatrixEvent(m, room);
            if (e.type == EventTypes.Encrypted) {
              try {
                e = await client.encryption!.decryptRoomEvent(
                  e,
                  waitForKeyBackupAndRetry: true,
                );
              } catch (_) {
                continue;
              }
            }
            final item = _item(e);
            if (item != null) items.add(item);
          }
          for (var i = 0; i < items.length; i += 200) {
            await _call('add', {
              'key_fp': _fp,
              'items': items.sublist(i, (i + 200).clamp(0, items.length)),
            });
          }
          _entries += items.length;
          final done = resp.end == null || resp.chunk.isEmpty;
          await _call('progress', {
            'room_id': room.id,
            'token': resp.end ?? '',
            'done': done,
          });
          _show();
          if (done) break;
          from = resp.end;
          await Future.delayed(const Duration(milliseconds: 250));
        }
        _roomsDone++;
        _show();
      }
      _backfilling = false;
      _show();
    } catch (e, s) {
      Logs().w('[PrivateSearch] history catch-up paused', e, s);
      _backfilling = false;
      _show();
      // Picks up where it stopped (the server kept the position).
      Timer(const Duration(minutes: 10), () async {
        try {
          final st = (await _call('status')) as Map;
          unawaited(_backfill((st['progress'] as Map?) ?? {}));
        } catch (_) {}
      });
    }
  }

  /// Messages containing every word of [query] (2+ letters each), newest
  /// first. Empty when the index isn't ready: search is a bonus, never an error.
  Future<List<MessageSearchHit>> search(String query, {int limit = 30}) async {
    final key = _key;
    final words = SearchTokens.queryWords(query);
    final pieces = SearchTokens.queryPieces(query);
    if (key == null || words.isEmpty || pieces.isEmpty) return [];
    try {
      final resp =
          (await _call('search', {
                'key_fp': _fp,
                'tokens': SearchTokens.tokens(key, pieces.take(300)),
                'limit': limit * 2,
              }))
              as Map;
      final candidates = (resp['results'] as List).cast<Map>();
      final hits = <MessageSearchHit>[];
      for (var i = 0; i < candidates.length && hits.length < limit; i += 8) {
        final batch = await Future.wait(
          candidates.skip(i).take(8).map((c) async {
            final room = client.getRoomById(RoomId(c['room_id'] as String));
            if (room == null) return null;
            try {
              final e = await room.getEventById(
                EventId(c['event_id'] as String),
              );
              if (e == null || e.type != EventTypes.Message) return null;
              final text = e.calcUnlocalizedBody(
                hideReply: true,
                hideEdit: true,
              );
              if (!SearchTokens.matches(text, words)) return null;
              return MessageSearchHit(
                roomId: room.id,
                eventId: e.eventId,
                sender: e.senderId,
                snippet: SearchTokens.snippet(text, words),
                time: e.originServerTs,
                hasLink: looksLikeLink(text),
              );
            } catch (_) {
              return null;
            }
          }),
        );
        hits.addAll(batch.nonNulls);
      }
      return hits.take(limit).toList();
    } catch (e) {
      Logs().w('[PrivateSearch] search failed', e);
      return [];
    }
  }

  void dispose() {
    _live?.cancel();
    _flush?.cancel();
  }
}
