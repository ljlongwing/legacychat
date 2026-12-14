// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:matrix/matrix.dart';

/// LJ fork: voice message → text via /_lj/transcribe (matrix-search on
/// dockervm → Whisper). The audio is decrypted here first, so it works in
/// encrypted chats too. Only on LJ's homeserver.
// shortcut: transcripts are cached for this app run only; persist if re-asking gets annoying.
final _cache = <String, Future<String>>{};

Future<String> transcribeVoice(Event event) =>
    _cache[event.eventId] ??= _transcribe(event).catchError((Object e) {
      _cache.remove(event.eventId); // let a retry try again
      throw e;
    });

Future<String> _transcribe(Event event) async {
  final client = event.room.client;
  final file = await event.downloadAndDecryptAttachment();
  final resp = await client.httpClient
      .post(
        client.homeserver!.resolve('/_lj/transcribe'),
        headers: {'Authorization': 'Bearer ${client.accessToken}'},
        body: file.bytes,
      )
      .timeout(const Duration(minutes: 3));
  if (resp.statusCode != 200) {
    throw Exception('Transcription failed (${resp.statusCode})');
  }
  final text =
      (jsonDecode(utf8.decode(resp.bodyBytes)) as Map)['text'] as String? ?? '';
  return text.trim().isEmpty ? '(no speech heard)' : text.trim();
}
