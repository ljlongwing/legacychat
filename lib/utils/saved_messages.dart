// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/legacy_options.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: bookmarked messages, in global account data so every device sees
/// them. Each keeps a copy of the text so the list needs no timeline loads.
const _savedKey = 'tech.mylegacy.saved';
// shortcut: one account-data blob; fine for hundreds, split if it grows big.
const _maxSaved = 500;

extension SavedMessages on Client {
  List<Map<String, Object?>> get savedMessages =>
      (accountData[_savedKey]?.content.tryGetList<Map<String, Object?>>(
                'items',
              ) ??
              [])
          .toList();

  bool isSaved(String eventId) =>
      savedMessages.any((m) => m['event_id'] == eventId);

  Future<void> toggleSaved(Event event, String body) async {
    final items = savedMessages;
    final had = items.length;
    items.removeWhere((m) => m['event_id'] == event.eventId);
    if (items.length == had) {
      items.insert(0, {
        'room_id': event.roomId,
        'event_id': event.eventId,
        'sender': event.senderFromMemoryOrFallback.calcDisplayname(),
        // Text only where the user allows copies on the server.
        if (serverCopiesAllowed()) 'body': body,
        'ts': event.originServerTs.millisecondsSinceEpoch,
      });
    }
    await setAccountData(userID!, _savedKey, {
      'items': items.take(_maxSaved).toList(),
    });
  }
}

Future<void> showSavedMessages(BuildContext context, Client client) {
  var query = '';
  return showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setQuery) => StreamBuilder(
        stream: client.onSync.stream.where(
          (s) => s.accountData?.any((e) => e.type == _savedKey) ?? false,
        ),
        builder: (context, _) {
          final items = client.savedMessages;
          final l10n = MatrixLocals(L10n.of(context));
          String roomName(Map m) =>
              client
                  .getRoomById(RoomId(m['room_id'] as String? ?? ''))
                  ?.getLocalizedDisplayname(l10n) ??
              '';
          // LJ fork: search saved messages by text, sender or chat name.
          final q = query.trim().toLowerCase();
          final shown = q.isEmpty
              ? items
              : items
                    .where(
                      (m) => [
                        m['body'],
                        m['sender'],
                        roomName(m),
                      ].any((v) => '${v ?? ''}'.toLowerCase().contains(q)),
                    )
                    .toList();
          return AlertDialog(
            title: const Text('Saved messages'),
            content: SizedBox(
              width: 480,
              child: items.isEmpty
                  ? const Text(
                      'Nothing saved yet. Right-click or long-press a '
                      'message and choose "Save message".',
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (items.length > 3)
                          TextField(
                            autofocus: true,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Search saved messages',
                            ),
                            onChanged: (v) => setQuery(() => query = v),
                          ),
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            children: [
                              for (final m in shown)
                                ListTile(
                                  dense: true,
                                  title: Text(
                                    m['body'] as String? ??
                                        'Message (text not kept on the server; tap to open)',
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    '${m['sender']} · '
                                    '${roomName(m)} · '
                                    '${DateTime.fromMillisecondsSinceEpoch(m['ts'] as int? ?? 0).localizedTimeShort(context)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: IconButton(
                                    icon: const Icon(
                                      Icons.bookmark_remove_outlined,
                                    ),
                                    tooltip: 'Remove',
                                    onPressed: () => client.setAccountData(
                                      client.userID!,
                                      _savedKey,
                                      {
                                        'items': items
                                            .where(
                                              (i) =>
                                                  i['event_id'] !=
                                                  m['event_id'],
                                            )
                                            .toList(),
                                      },
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.of(context).pop();
                                    context.go(
                                      Uri(
                                        path: '/rooms/${m['room_id']}',
                                        queryParameters: {
                                          'event': m['event_id'],
                                        },
                                      ).toString(),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(L10n.of(context).close),
              ),
            ],
          );
        },
      ),
    ),
  );
}
