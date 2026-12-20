// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: "Catch me up" (summary + suggested replies) and Translate, from
// the server add-on's /_lj/ai (→ the server owner's Ollama). The text is
// decrypted here and sent to that server; the first use asks first.

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Set from the add-on's /_lj/status (see transcribe.dart).
bool aiAvailable = false;

Future<Map<String, Object?>> _ask(
  Client client,
  Map<String, String> body,
) async {
  final resp = await client.httpClient
      .post(
        client.homeserver!.resolve('/_lj/ai'),
        headers: {
          'Authorization': 'Bearer ${client.accessToken}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode(body),
      )
      .timeout(const Duration(minutes: 2));
  final json = jsonDecode(utf8.decode(resp.bodyBytes));
  if (resp.statusCode != 200 || json is! Map<String, Object?>) {
    throw Exception(json is Map ? json['error'] : 'AI request failed');
  }
  return json;
}

Future<bool> _consent(BuildContext context) async {
  if (AppSettings.aiConsent.value) return true;
  final ok = await showOkCancelAlertDialog(
    context: context,
    title: 'Use your server\'s AI?',
    message:
        'The messages are sent to the AI on your Matrix server (its owner '
        'runs it). Nothing is stored there. Encrypted chats too: they are '
        'decrypted on this device first.',
    okLabel: 'Continue',
    cancelLabel: 'Cancel',
  );
  if (ok != OkCancelResult.ok) return false;
  await AppSettings.aiConsent.setItem(true);
  return true;
}

/// "Name: text" lines, oldest first, for the summary.
String chatTranscript(List<Event> oldestFirst, String myId) {
  const textTypes = {
    MessageTypes.Text,
    MessageTypes.Notice,
    MessageTypes.Emote,
  };
  return [
    for (final e in oldestFirst)
      if (e.type == EventTypes.Message && e.body.trim().isNotEmpty)
        (
          e.senderId == myId
              ? 'Me'
              : e.senderFromMemoryOrFallback.calcDisplayname(),
          textTypes.contains(e.messageType)
              ? e.body
              : '[${e.messageType.replaceFirst('m.', '')}]',
        ),
  ].map((l) => '${l.$1}: ${l.$2}').join('\n');
}

Future<void> showCatchUp(
  BuildContext context,
  Room room,
  List<Event> oldestFirst,
  void Function(String reply) onReply,
) async {
  final text = chatTranscript(oldestFirst, room.client.userID!);
  if (text.isEmpty || !await _consent(context) || !context.mounted) return;
  final answer = _ask(room.client, {'task': 'summary', 'text': text});
  await showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: FutureBuilder(
          future: answer,
          builder: (context, snap) {
            if (snap.hasError) {
              return Text('Could not summarize: ${snap.error}');
            }
            if (!snap.hasData) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator.adaptive()),
              );
            }
            final replies = (snap.data!['replies'] as List? ?? [])
                .whereType<String>()
                .where((r) => r.trim().isNotEmpty);
            return Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                const Text(
                  'Catch me up',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SelectableText('${snap.data!['summary'] ?? ''}'),
                if (replies.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('Reply with'),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in replies)
                        ActionChip(
                          label: Text(r),
                          onPressed: () {
                            Navigator.of(sheet).pop();
                            onReply(r);
                          },
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    ),
  );
}

Future<void> showTranslation(BuildContext context, Event event) async {
  if (!await _consent(context) || !context.mounted) return;
  final lang = Localizations.localeOf(context).toLanguageTag();
  final answer = _ask(event.room.client, {
    'task': 'translate',
    'text': event.body,
    'lang': lang,
  });
  await showDialog(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Translation'),
      content: FutureBuilder(
        future: answer,
        builder: (context, snap) => snap.hasError
            ? Text('Could not translate: ${snap.error}')
            : snap.hasData
            ? SelectableText('${snap.data!['text'] ?? ''}')
            : const Center(child: CircularProgressIndicator.adaptive()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
