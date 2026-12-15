import 'dart:io';

import 'package:matrix/matrix.dart';
import 'package:win32_registry/win32_registry.dart';

/// "Start with Windows" (a Run entry) and "Start minimized" (the entry
/// passes --hidden, so the sign-in launch goes straight to the tray).
abstract class WindowsAutostart {
  static const _runKey = r'Software\Microsoft\Windows\CurrentVersion\Run';
  static const _name = 'LegacyChat';
  static const _hiddenArg = '--hidden';

  static T _withKey<T>(T Function(RegistryKey key) f) {
    final key = CURRENT_USER.open(
      _runKey,
      config: const RegistryOpenConfig(access: .readWrite, create: true),
    );
    try {
      return f(key);
    } finally {
      key.close();
    }
  }

  /// Null when there is no entry, or the key can't be read (shown as off).
  static String? get _entry {
    try {
      return _withKey((k) => k.getString(_name));
    } catch (e) {
      Logs().w('Unable to read Start with Windows entry', e);
      return null;
    }
  }

  static bool get enabled => _entry != null;

  static bool get minimized => _entry?.contains(_hiddenArg) ?? true;

  static void set({required bool enabled, required bool minimized}) =>
      _withKey((k) {
        if (enabled) {
          final exe = '"${Platform.resolvedExecutable}"';
          k.setValue(
            _name,
            RegistryValue.string(minimized ? '$exe $_hiddenArg' : exe),
          );
        } else if (k.getString(_name) != null) {
          k.removeValue(_name);
        }
      });

  /// Keeps the entry pointing at this exe after the app was moved/reinstalled.
  static void refresh() {
    if (Platform.isWindows && enabled) {
      set(enabled: true, minimized: minimized);
    }
  }
}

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
