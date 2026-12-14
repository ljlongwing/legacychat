// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// LJ fork: private search. Text becomes keyed tokens (HMAC with a key only
/// the user's devices have), so the server can match searches to messages
/// without being able to read the words.
///
/// Each word gives: the whole word, its first two letters, and every
/// three-letter piece. Pieces make partial matches work ("milk" finds
/// "milkshake", "shake" finds it too). A search sends the pieces of its words
/// and needs all of them; the device then checks the decrypted text, which
/// drops chance matches.
abstract class SearchTokens {
  /// Longer "words" (long links, codes) only index their start.
  static const maxWordLength = 40;

  static final _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  static Iterable<String> words(String text) => _word
      .allMatches(text.toLowerCase())
      .map((m) => m[0]!)
      .map((w) => w.length > maxWordLength ? w.substring(0, maxWordLength) : w);

  /// Plain-text pieces of [text] for the index (before keying).
  static Set<String> indexPieces(String text) {
    final out = <String>{};
    for (final w in words(text)) {
      out.add('w:$w');
      if (w.length >= 2) out.add('p:${w.substring(0, 2)}');
      for (var i = 0; i + 3 <= w.length; i++) {
        out.add('t:${w.substring(i, i + 3)}');
      }
    }
    return out;
  }

  /// Pieces a message must have to match [query]. Words of one letter are
  /// ignored; two letters match words starting with them.
  static Set<String> queryPieces(String query) {
    final out = <String>{};
    for (final w in words(query)) {
      if (w.length == 2) out.add('p:$w');
      for (var i = 0; i + 3 <= w.length; i++) {
        out.add('t:${w.substring(i, i + 3)}');
      }
    }
    return out;
  }

  /// The words a search looks for (to check results and bold them).
  static List<String> queryWords(String query) =>
      words(query).where((w) => w.length >= 2).toSet().toList();

  /// Whether decrypted [text] really contains every query word.
  static bool matches(String text, List<String> queryWords) {
    final lower = text.toLowerCase();
    return queryWords.isNotEmpty && queryWords.every(lower.contains);
  }

  /// The search key, derived from the key-backup secret every verified
  /// device of the user has (the server never does).
  static List<int> keyFromBackupSecret(String secret) => Hmac(
    sha256,
    utf8.encode(secret),
  ).convert(utf8.encode('legacychat-private-search-v1')).bytes;

  /// Tells the server which key an index was built with (not the key).
  static String fingerprint(List<int> key) => base64Url
      .encode(Hmac(sha256, key).convert(utf8.encode('fingerprint')).bytes)
      .substring(0, 22);

  /// 8 bytes of HMAC-SHA256, base64url without padding.
  static String token(List<int> key, String piece) => base64Url
      .encode(
        Hmac(sha256, key).convert(utf8.encode('v1|$piece')).bytes.sublist(0, 8),
      )
      .replaceAll('=', '');

  static List<String> tokens(List<int> key, Iterable<String> pieces) => [
    for (final p in pieces) token(key, p),
  ];

  /// A short piece of [text] around the first match, query words marked as
  /// [[word]] (the search results bold them).
  static String snippet(String text, List<String> queryWords) {
    var flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = flat.toLowerCase();
    var first = flat.length;
    for (final w in queryWords) {
      final i = lower.indexOf(w);
      if (i >= 0 && i < first) first = i;
    }
    if (first == flat.length) first = 0;
    final start = first > 60 ? flat.lastIndexOf(' ', first - 50) + 1 : 0;
    final end = start + 160 < flat.length ? start + 160 : flat.length;
    flat =
        '${start > 0 ? '…' : ''}${flat.substring(start, end)}${end < flat.length ? '…' : ''}';
    if (queryWords.isEmpty) return flat;
    final pattern = RegExp(
      queryWords.map(RegExp.escape).join('|'),
      caseSensitive: false,
    );
    return flat.replaceAllMapped(pattern, (m) => '[[${m[0]}]]');
  }
}
