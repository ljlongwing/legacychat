import 'dart:io';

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

  static String? get _entry => _withKey((k) => k.getString(_name));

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
