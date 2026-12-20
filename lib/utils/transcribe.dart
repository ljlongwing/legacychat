// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/ai_assist.dart';
import 'package:fluffychat/utils/private_search/private_search.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: voice message → text via the server add-on's /_lj/transcribe
/// (→ a Whisper server). The audio is decrypted here first, so it works in
/// encrypted chats too, and the server hears it.
// shortcut: transcripts are cached for this app run only; persist if re-asking gets annoying.
final _cache = <String, Future<String>>{};

/// Whether the homeserver runs the LegacyChat server add-on's Transcribe
/// (checked once per run); other servers never see the Transcribe button.
bool transcribeAvailable = false;
bool _probed = false;

/// Asks the add-on what it offers (GET /_lj/status) and starts what's there:
/// Transcribe and private search. Retried on later syncs until it answers.
Future<void> probeTranscribe(Client client) async {
  if (client.homeserver == null) return;
  if (_probed) {
    // Private search may still be waiting for the key backup to unlock.
    if (_bindex) unawaited(PrivateSearch.of(client).start());
    return;
  }
  _probed = true;
  try {
    final resp = await client.httpClient
        .get(
          client.homeserver!.resolve('/_lj/status'),
          headers: {'Authorization': 'Bearer ${client.accessToken}'},
        )
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) return;
    final features =
        (jsonDecode(utf8.decode(resp.bodyBytes))['features'] as List? ??
        const []);
    transcribeAvailable = features.contains('transcribe');
    aiAvailable = features.contains('ai');
    _bindex = features.contains('bindex');
    bridgesAvailable.value = features.contains('bridges');
    signinAvailable = features.contains('signin');
    AppSettings.bridgesAvailable.setItem(bridgesAvailable.value);
    if (_bindex) unawaited(PrivateSearch.of(client).start());
  } catch (_) {
    _probed = false; // offline: try again on a later sync
  }
}

bool _bindex = false;

/// The add-on runs a sign-in browser: the web version can sign in to networks
/// that only accept their own web page (see server-addon/signin.go).
bool signinAvailable = false;

/// The add-on relays this server's bridges: Settings shows "Networks".
final bridgesAvailable = ValueNotifier(AppSettings.bridgesAvailable.value);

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
