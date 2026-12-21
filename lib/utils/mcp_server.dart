import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/private_search/private_search.dart';
import 'package:matrix/matrix.dart';

/// Lets AI assistants (Claude, etc.) read, search and optionally send chats
/// through this desktop app, over MCP's HTTP transport on 127.0.0.1 only.
/// The desktop app is used because it holds the decryption keys; the server
/// never sees plain text. Reading never moves read markers.
class LegacyMcp {
  LegacyMcp(this.client);

  final Client client;

  static const port = 23373;
  static HttpServer? _server;

  static String get url => 'http://127.0.0.1:$port/mcp';

  static String get token {
    if (AppSettings.mcpToken.value.isEmpty) {
      final r = Random.secure();
      AppSettings.mcpToken.setItem(
        base64Url.encode(List.generate(24, (_) => r.nextInt(256))),
      );
    }
    return AppSettings.mcpToken.value;
  }

  static String get setupCommand =>
      'claude mcp add --transport http legacychat $url '
      '--header "Authorization: Bearer $token"';

  /// Starts or stops the server to match the setting.
  // shortcut: serves the first signed-in account only; add an account
  // argument to the tools if multi-account users ask.
  static Future<void> apply(Client client) async {
    if (!AppSettings.mcpServer.value) {
      await _server?.close(force: true);
      _server = null;
      return;
    }
    if (_server != null) return;
    final expected = token;
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } catch (e) {
      Logs().w('[MCP] could not listen on $port', e);
      return;
    }
    final mcp = LegacyMcp(client);
    _server!.listen((req) async {
      final res = req.response;
      try {
        if (!allowed(
          req.headers.value('authorization'),
          req.headers.value('origin'),
          expected,
        )) {
          res.statusCode = HttpStatus.unauthorized;
        } else if (req.method != 'POST') {
          res.statusCode = HttpStatus.methodNotAllowed;
        } else {
          final msg = jsonDecode(await utf8.decodeStream(req));
          final reply = msg is Map ? await mcp.handle(msg) : null;
          if (reply == null) {
            res.statusCode = HttpStatus.accepted;
          } else {
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode(reply));
          }
        }
      } catch (e) {
        res.statusCode = HttpStatus.badRequest;
      }
      await res.close();
    });
  }

  /// Bearer token must match; a browser Origin must be local (blocks
  /// web pages reaching 127.0.0.1 via DNS rebinding).
  static bool allowed(String? auth, String? origin, String expected) {
    if (expected.isEmpty || auth != 'Bearer $expected') return false;
    if (origin == null) return true;
    final host = Uri.tryParse(origin)?.host;
    return host == '127.0.0.1' || host == 'localhost';
  }

  static const _tools = [
    {
      'name': 'list_chats',
      'description':
          'List chats, most recent first. Each has an id, name, network '
          '(WhatsApp, Signal, ...; null for Matrix), unread count and the '
          'last message.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string', 'description': 'Filter by chat name'},
          'unread_only': {'type': 'boolean'},
          'limit': {'type': 'integer', 'default': 30},
        },
      },
    },
    {
      'name': 'read_messages',
      'description':
          'Recent messages of one chat, oldest first. Does not mark anything '
          'as read.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'chat_id': {'type': 'string'},
          'limit': {'type': 'integer', 'default': 30, 'maximum': 200},
        },
        'required': ['chat_id'],
      },
    },
    {
      'name': 'search_messages',
      'description':
          'Search message text across all chats (whole or partial words). '
          'Needs the LegacyChat server add-on; returns nothing without it.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'query': {'type': 'string'},
          'limit': {'type': 'integer', 'default': 20},
        },
        'required': ['query'],
      },
    },
    {
      'name': 'send_message',
      'description':
          'Send a text message to a chat as the user. Only works when the '
          'user has allowed sending in LegacyChat settings.',
      'inputSchema': {
        'type': 'object',
        'properties': {
          'chat_id': {'type': 'string'},
          'text': {'type': 'string'},
        },
        'required': ['chat_id', 'text'],
      },
    },
  ];

  /// One JSON-RPC message in, the reply out (null for notifications).
  Future<Map<String, Object?>?> handle(Map msg) async {
    final id = msg['id'];
    if (id == null) return null;
    final params = (msg['params'] as Map?) ?? const {};
    Map<String, Object?> ok(Object result) => {
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    };
    switch (msg['method']) {
      case 'initialize':
        return ok({
          'protocolVersion': params['protocolVersion'] ?? '2025-06-18',
          'capabilities': {'tools': {}},
          'serverInfo': {'name': 'legacychat', 'version': '1'},
        });
      case 'ping':
        return ok({});
      case 'tools/list':
        return ok({'tools': _tools});
      case 'tools/call':
        final args = (params['arguments'] as Map?) ?? const {};
        try {
          final out = await _call(params['name'] as String?, args);
          return ok({
            'content': [
              {'type': 'text', 'text': jsonEncode(out)},
            ],
          });
        } catch (e) {
          return ok({
            'isError': true,
            'content': [
              {'type': 'text', 'text': '$e'},
            ],
          });
        }
      default:
        return {
          'jsonrpc': '2.0',
          'id': id,
          'error': {'code': -32601, 'message': 'Unknown method'},
        };
    }
  }

  Room _room(Map args) {
    final room = client.getRoomById(RoomId('${args['chat_id']}'));
    if (room == null || room.membership != Membership.join) {
      throw 'No chat with id ${args['chat_id']}';
    }
    return room;
  }

  static String _text(Event e) => e.type == EventTypes.Encrypted
      ? '(could not decrypt)'
      : e.calcUnlocalizedBody(hideReply: true, hideEdit: true);

  Future<Object?> _call(String? name, Map args) async {
    switch (name) {
      case 'list_chats':
        final query = '${args['query'] ?? ''}'.toLowerCase();
        final limit = (args['limit'] as num?)?.toInt() ?? 30;
        final rooms =
            client.rooms
                .where((r) => r.membership == Membership.join)
                .where(
                  (r) => args['unread_only'] != true || r.isUnreadOrInvited,
                )
                .where(
                  (r) =>
                      query.isEmpty ||
                      r.getLocalizedDisplayname().toLowerCase().contains(query),
                )
                .toList()
              ..sort(
                (a, b) => b.latestEventReceivedTime.compareTo(
                  a.latestEventReceivedTime,
                ),
              );
        return [
          for (final r in rooms.take(limit))
            {
              'id': r.id,
              'name': r.getLocalizedDisplayname(),
              'network': NetworkSounds.networkOf(r),
              'unread': r.notificationCount,
              'last_activity': r.latestEventReceivedTime.toIso8601String(),
              if (r.lastEvent != null)
                'last_message':
                    '${r.lastEvent!.senderFromMemoryOrFallback.calcDisplayname()}: '
                    '${_text(r.lastEvent!)}',
            },
        ];
      case 'read_messages':
        final room = _room(args);
        final limit = ((args['limit'] as num?)?.toInt() ?? 30).clamp(1, 200);
        final timeline = await room.getTimeline();
        try {
          bool isMsg(Event e) =>
              e.type == EventTypes.Message || e.type == EventTypes.Encrypted;
          var tries = 0;
          while (timeline.events.where(isMsg).length < limit &&
              timeline.canRequestHistory &&
              tries++ < 10) {
            await timeline.requestHistory(historyCount: 50);
          }
          final events = timeline.events
              .where(isMsg)
              .where((e) => e.relationshipType != RelationshipTypes.edit)
              .take(limit)
              .toList()
              .reversed;
          return [
            for (final e in events)
              {
                'time': e.originServerTs.toIso8601String(),
                'from': e.senderId == client.userID
                    ? 'me'
                    : e.senderFromMemoryOrFallback.calcDisplayname(),
                'text': _text(e),
              },
          ];
        } finally {
          timeline.cancelSubscriptions();
        }
      case 'search_messages':
        final hits = await PrivateSearch.of(client).search(
          '${args['query'] ?? ''}',
          limit: (args['limit'] as num?)?.toInt() ?? 20,
        );
        return [
          for (final h in hits)
            {
              'chat_id': h.roomId,
              'chat': client
                  .getRoomById(RoomId(h.roomId))
                  ?.getLocalizedDisplayname(),
              'time': h.time.toIso8601String(),
              'from':
                  client
                      .getRoomById(RoomId(h.roomId))
                      ?.unsafeGetUserFromMemoryOrFallback(UserId(h.sender))
                      .calcDisplayname() ??
                  h.sender,
              'text': h.snippet,
            },
        ];
      case 'send_message':
        if (!AppSettings.mcpAllowSend.value) {
          throw 'Sending is turned off. The user can allow it in LegacyChat: '
              'Settings → Chat → AI assistant access.';
        }
        final text = '${args['text'] ?? ''}'.trim();
        if (text.isEmpty) throw 'text is empty';
        final eventId = await _room(args).sendTextEvent(text);
        return {'sent': eventId != null};
      default:
        throw 'Unknown tool $name';
    }
  }
}
