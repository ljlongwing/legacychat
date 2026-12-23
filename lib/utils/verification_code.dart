import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: one-time codes in texts ("Your code is 123456") for the
/// notification's "Copy code" button.
abstract class VerificationCode {
  static final _hint = RegExp(
    r'code|otp|passcode|pin\b|verif|2fa|one[- ]time|login|sign[- ]in|security',
    caseSensitive: false,
  );
  // 4-8 digits, or 3+3 split by a space/dash ("123-456"); not part of a
  // longer number, a phone number, an amount ($12.50) or a time (12:30).
  static final _code = RegExp(
    r'(?<![\d$.,:/]|\d-)(\d{3}[- ]\d{3}|\d{4,8})(?!\d|[.,:/-]\d)',
  );

  /// The code in [text], digits only, or null.
  static String? find(String text) {
    if (!_hint.hasMatch(text)) return null;
    final m = _code.firstMatch(text);
    return m?.group(1)!.replaceAll(RegExp(r'[- ]'), '');
  }

  /// The code in a message someone else just sent, for the "Use code" button
  /// while signing in to a network. Older ones are history being copied in.
  static String? justArrived(Event event) =>
      event.type != EventTypes.Message ||
          event.senderId == event.room.client.userID ||
          DateTime.now().difference(event.originServerTs) >
              const Duration(minutes: 5)
      ? null
      : find(event.body);

  static const _channel = MethodChannel('io.github.ljlongwing.legacychat/clip');

  /// Copies via the app-level native channel (works with no activity), else
  /// Flutter's clipboard.
  static Future<void> copy(String code) async {
    try {
      await _channel.invokeMethod('copy', code);
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: code));
    }
  }
}
