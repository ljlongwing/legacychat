// Web build stand-ins for the desktop-only helpers in raise_window.dart,
// user_idle.dart, pop_out_window.dart and windows_autostart.dart (they use dart:ffi / the Windows
// registry, which a browser build can't compile). Picked by conditional imports.

import 'package:flutter/foundation.dart';

void raiseAppWindow() {}

final poppedOut = ValueNotifier(false);
void togglePopOut() {}

Duration? systemIdleTime() => null;

abstract class WindowsAutostart {
  static bool get enabled => false;
  static bool get minimized => true;
  static void set({required bool enabled, required bool minimized}) {}
  static void refresh() {}
}

abstract class WindowsCloseToTray {
  static bool get value => true;
  static void set(bool toTray) {}
}
