import 'package:flutter/services.dart';

/// LJ fork: Android quick-reply popup over other apps (QuickReplyPopup.kt).
abstract class QuickReplyPopup {
  static const _channel = MethodChannel(
    'io.github.ljlongwing.legacychat/popup',
  );

  static Future<bool> canDraw() async =>
      await _channel.invokeMethod<bool>('canDraw') ?? false;

  /// Opens Android's "Display over other apps" page if not yet allowed.
  static Future<void> ensurePermission() async {
    if (!await canDraw()) await _channel.invokeMethod('requestPermission');
  }

  /// [id] must be the chat notification's id: the popup's buttons fire
  /// that notification's own Reply / Mark read / open actions.
  static Future<void> show({
    required int id,
    required String title,
    required String subtitle,
    required String body,
    Uint8List? avatar,
  }) async {
    try {
      await _channel.invokeMethod('show', {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'body': body,
        'avatar': avatar,
      });
    } on MissingPluginException {
      // Not registered in this engine; the normal notification still shows.
    }
  }
}
