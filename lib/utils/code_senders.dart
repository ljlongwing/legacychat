// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: which chats are verification-code senders (bank, PayPal, …):
// a short-code sender (4-6 digits) whose newest text looks like a code.

import 'package:fluffychat/config/setting_keys.dart';
import 'package:matrix/matrix.dart';

final _shortCode = RegExp(r'^\d{4,6}$');
final _codeWords = RegExp(
  r'\b(code|passcode|verification|verify|one[- ]time|otp|pin)\b',
  caseSensitive: false,
);
final _digits = RegExp(r'(?<![\d.,/:-])\d{4,8}(?![\d.,/:-]?\d)');

/// The code in [text] ("PayPal: 881727 is your security code" → 881727).
String? extractCode(String text) =>
    _codeWords.hasMatch(text) ? _digits.firstMatch(text)?.group(0) : null;

Set<String> get _excluded => AppSettings.notCodeSenders.value
    .split(',')
    .where((s) => s.isNotEmpty)
    .toSet();

extension CodeSenderRoom on Room {
  /// shortcut: only the newest message is checked; a sender whose last text
  /// isn't a code (e.g. a fraud alert) shows in the main list until the next code.
  bool get isCodeSender {
    if (!isDirectChat || _excluded.contains(id)) return false;
    if (!_shortCode.hasMatch(getLocalizedDisplayname().replaceAll(' ', ''))) {
      return false;
    }
    final last = lastEvent;
    // A reaction (or a removed one) on a code sender's text is the preview
    // event now, not the text: keep the chat in the folder.
    // shortcut: can't see the reacted-to text here, so any reaction counts.
    if (last?.type == EventTypes.Reaction) return true;
    final body = last?.body;
    return body != null && extractCode(body) != null;
  }

  Future<void> setNotCodeSender() =>
      AppSettings.notCodeSenders.setItem({..._excluded, id}.join(','));

  /// A short-code sender that isn't sending codes (sales, alerts…).
  bool get isPromotionSender =>
      isDirectChat &&
      !_notPromotion.contains(id) &&
      _shortCode.hasMatch(getLocalizedDisplayname().replaceAll(' ', '')) &&
      !isCodeSender;

  Future<void> setNotPromotionSender() =>
      AppSettings.notPromotionSenders.setItem({..._notPromotion, id}.join(','));
}

Set<String> get _notPromotion => AppSettings.notPromotionSenders.value
    .split(',')
    .where((s) => s.isNotEmpty)
    .toSet();
