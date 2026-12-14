// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// LJ fork: the composer draft is also kept in per-room account data, so a
/// message started on the phone can be finished on the PC.
const _draftKey = 'tech.mylegacy.draft';

extension DraftSync on Room {
  /// The draft another device saved last; text '' means it was sent/cleared.
  (String, int)? get serverDraft {
    final c = roomAccountData[_draftKey]?.content;
    final text = c?.tryGet<String>('text');
    final ts = c?.tryGet<int>('ts');
    return text == null || ts == null ? null : (text, ts);
  }

  Future<void> putServerDraft(String text, int ts) => client
      .setAccountDataPerRoom(client.userID!, id, _draftKey, {
        'text': text,
        'ts': ts,
      })
      .catchError((e) => Logs().w('Saving draft to server failed', e));
}

/// The newer of this device's draft and the server's (offline edits stay
/// local until the next save, so the server copy can be the stale one).
String pickDraft(String? local, int localTs, (String, int)? server) =>
    server != null && server.$2 > localTs ? server.$1 : local ?? '';
