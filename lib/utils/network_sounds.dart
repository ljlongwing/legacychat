// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: a different notification sound per bridged network (Beeper has
/// this). Android: one notification channel per network, whose sound the
/// user picks in Android's own channel settings. Windows: one of the
/// built-in toast sounds, chosen in LegacyChat's notification settings.
abstract class NetworkSounds {
  /// The bridged network of [room], or null for plain Matrix chats.
  static String? networkOf(Room room) {
    final name = room.bridgeProtocolName;
    if (name == null || name.startsWith('Matrix') || name == 'Beeper') {
      return null;
    }
    return name;
  }

  /// Networks the user has chats on, sorted.
  static List<String> networksIn(Client client) =>
      {for (final r in client.rooms) ?networkOf(r)}.toList()..sort();

  // ---- Android ----

  static String channelId(String network) =>
      'net_${network.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

  static final _created = <String>{};

  /// The channel for [room]'s network (created on first use), or null to
  /// keep the normal message channel.
  static Future<String?> androidChannelFor(Room room) async {
    final network = networkOf(room);
    if (network == null) return null;
    await _ensureChannel(network);
    return channelId(network);
  }

  static Future<void> _ensureChannel(String network) async {
    final id = channelId(network);
    if (_created.add(id)) {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              id,
              '$network messages',
              description: 'New messages from $network chats',
              importance: Importance.high,
            ),
          );
    }
  }

  static const _native = MethodChannel(
    'io.github.ljlongwing.legacychat/notif_settings',
  );

  /// Opens Android's settings for [network]'s channel, where the sound is set.
  static Future<void> openAndroidChannel(String network) async {
    await _ensureChannel(network);
    await _native.invokeMethod('openChannel', channelId(network));
  }

  // ---- Windows ----

  static const windowsChoices = {
    'default': 'Default',
    'im': 'Instant message',
    'sms': 'Text message',
    'mail': 'Mail',
    'reminder': 'Reminder',
    'silent': 'Silent',
  };

  static Map<String, String> get _windows {
    try {
      return (jsonDecode(AppSettings.networkSounds.value) as Map)
          .cast<String, String>();
    } catch (_) {
      return {};
    }
  }

  static String windowsSoundOf(String network) =>
      _windows[network] ?? 'default';

  static Future<void> setWindowsSound(String network, String sound) {
    final map = _windows;
    if (sound == 'default') {
      map.remove(network);
    } else {
      map[network] = sound;
    }
    return AppSettings.networkSounds.setItem(jsonEncode(map));
  }

  /// Toast audio for [room], or null for the normal sound.
  static WindowsNotificationAudio? windowsAudioFor(Room room) {
    if (!PlatformInfos.isWindows) return null;
    final network = networkOf(room);
    if (network == null) return null;
    return switch (windowsSoundOf(network)) {
      'im' => WindowsNotificationAudio.preset(
        sound: WindowsNotificationSound.im,
      ),
      'sms' => WindowsNotificationAudio.preset(
        sound: WindowsNotificationSound.sms,
      ),
      'mail' => WindowsNotificationAudio.preset(
        sound: WindowsNotificationSound.mail,
      ),
      'reminder' => WindowsNotificationAudio.preset(
        sound: WindowsNotificationSound.reminder,
      ),
      'silent' => WindowsNotificationAudio.silent(),
      _ => null,
    };
  }
}
