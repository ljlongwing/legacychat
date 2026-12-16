// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: "Texts (Android phone)": this phone is the SMS/MMS network for the
// mautrix-phonesms bridge (PhoneSmsBridge.kt does the work in a foreground
// service). Dart only grants permissions and hands over the account.

import 'dart:convert';

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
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

  /// The service gets its own sign-in ("LegacyChat texts sync"): the app's
  /// token rotates every few minutes (refresh tokens) and the service runs
  /// without the app. Minted from this session via MSC3882 login tokens.
  static Future<void> _start(Client client, {bool newToken = true}) async {
    String? token;
    if (newToken) {
      final get = await client.httpClient.post(
        client.homeserver!.resolve('/_matrix/client/v1/login/get_token'),
        headers: {
          'Authorization': 'Bearer ${client.accessToken}',
          'Content-Type': 'application/json',
        },
        body: '{}',
      );
      final loginToken = (jsonDecode(get.body) as Map)['login_token'];
      if (loginToken is! String) {
        throw Exception('Server refused a sign-in for texts: ${get.body}');
      }
      final login = await client.httpClient.post(
        client.homeserver!.resolve('/_matrix/client/v3/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'type': 'm.login.token',
          'token': loginToken,
          'initial_device_display_name': 'LegacyChat texts sync',
        }),
      );
      token = (jsonDecode(login.body) as Map)['access_token'] as String?;
      if (token == null) {
        throw Exception('Server refused a sign-in for texts: ${login.body}');
      }
    }
    await _channel.invokeMethod('start', {
      'homeserver': client.homeserver.toString(),
      'token': token,
    });
  }

  static Future<void> disconnect() => _channel.invokeMethod('stop');

  /// On app start: keep the service's access token current while enabled.
  static Future<void> refresh(Client client) async {
    if (!supported) return;
    try {
      // Called while the client is still loading: wait until it can talk to
      // the server (the app's token is needed to mint the service's own).
      if (client.firstSyncReceived == null) {
        await client.onSync.stream.first.timeout(const Duration(minutes: 5));
      } else {
        await client.firstSyncReceived;
      }
      if (client.accessToken == null) return;
      final status = await _channel.invokeMapMethod<String, Object?>('status');
      if (status?['enabled'] != true) {
        // Self-heal: the bridge still has this phone as the account's texts
        // phone and texting is allowed, but the phone forgot (app data reset,
        // sign-out): turn the service back on.
        if (status?['permissions'] != true) return;
        final who = await BridgeApi(client, bridgeName).get('whoami');
        final logins = (who['logins'] as List?) ?? const [];
        if (!logins.any((l) => l is Map && l['name'] == status?['model'])) {
          return;
        }
        Logs().i('Texts (Android phone): turning the service back on');
        await _start(client);
        return;
      }
      // A new sign-in only if the service has none or it was signed out.
      final error = '${status?['last_error'] ?? ''}';
      await _start(
        client,
        newToken: status?['has_token'] != true || error.contains('HTTP 401'),
      );
    } catch (e) {
      Logs().w('Texts (Android phone) refresh failed', e);
    }
  }
}
