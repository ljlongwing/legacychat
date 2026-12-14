// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/transcribe.dart';
import 'package:matrix/matrix.dart';
import 'package:win32_registry/win32_registry.dart';

/// LJ fork: may synced drafts, saved-message text and contact notes be kept
/// (unencrypted) in account data on the server? 'auto' = only on a server
/// that runs the LegacyChat add-ons (i.e. one the user runs themselves).
bool serverCopiesAllowed() => switch (AppSettings.serverCopies.value) {
  'on' => true,
  'off' => false,
  _ => transcribeAvailable,
};

/// Windows: the close button hides to the tray (default) or quits. Read by
/// windows/runner/win32_window.cpp on WM_CLOSE.
abstract class WindowsCloseToTray {
  static const _key = r'Software\FluffyChat-LJ';
  static const _name = 'CloseToTray';

  static bool get value {
    if (!Platform.isWindows) return true;
    try {
      final k = CURRENT_USER.open(_key);
      try {
        return k.getInt(_name) != 0;
      } finally {
        k.close();
      }
    } catch (_) {
      return true; // no key yet = default
    }
  }

  static void set(bool toTray) {
    final k = CURRENT_USER.open(
      _key,
      config: const RegistryOpenConfig(access: .readWrite, create: true),
    );
    try {
      k.setValue(_name, RegistryValue.dword(toTray ? 1 : 0));
    } catch (e) {
      Logs().w('Unable to save close-to-tray setting', e);
    } finally {
      k.close();
    }
  }
}
