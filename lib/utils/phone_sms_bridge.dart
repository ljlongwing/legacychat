// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: "Texts (Android phone)": this phone is the SMS/MMS network for the
// mautrix-phonesms bridge (PhoneSmsBridge.kt does the work in a foreground
// service). Dart only grants permissions and hands over the account.

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

abstract class PhoneSmsBridge {
  static const bridgeName = 'phonesms';
  static const _channel = MethodChannel(
    'io.github.ljlongwing.legacychat/phonesms',
  );

  static bool get supported => !kIsWeb && PlatformInfos.isAndroid;

  /// Asks for the text permissions (waits up to a minute for the answer)
  /// and starts the service. False if texts permission was refused.
  static Future<bool> connect(Client client) async {
    if (await _channel.invokeMethod<bool>('hasPermissions') != true) {
      await _channel.invokeMethod('requestPermissions');
      for (var i = 0; i < 60; i++) {
        await Future.delayed(const Duration(seconds: 1));
        if (await _channel.invokeMethod<bool>('hasPermissions') == true) break;
      }
      if (await _channel.invokeMethod<bool>('hasPermissions') != true) {
        return false;
      }
    }
    await _start(client);
    return true;
  }

  static Future<void> _start(Client client) => _channel.invokeMethod('start', {
    'homeserver': client.homeserver.toString(),
    'token': client.accessToken,
  });

  static Future<void> disconnect() => _channel.invokeMethod('stop');

  /// On app start: keep the service's access token current while enabled.
  static Future<void> refresh(Client client) async {
    if (!supported || client.accessToken == null) return;
    try {
      final status = await _channel.invokeMapMethod<String, Object?>('status');
      if (status?['enabled'] == true) await _start(client);
    } catch (e) {
      Logs().w('Texts (Android phone) refresh failed', e);
    }
  }
}
