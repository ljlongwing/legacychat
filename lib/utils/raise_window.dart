import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Brings the app window to the front on Windows (also from the tray), like a
/// second launch does in windows/runner/main.cpp. No-op elsewhere.
void raiseAppWindow() {
  if (!Platform.isWindows) return;
  final user32 = DynamicLibrary.open('user32.dll');
  final findWindow = user32
      .lookupFunction<
        IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
        int Function(Pointer<Utf16>, Pointer<Utf16>)
      >('FindWindowW');
  final isIconic = user32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
  final showWindow = user32
      .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
        'ShowWindow',
      );
  final setForeground = user32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'SetForegroundWindow',
      );
  final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final title = 'LegacyChat'.toNativeUtf16();
  try {
    final hwnd = findWindow(cls, title);
    if (hwnd == 0) return;
    showWindow(
      hwnd,
      isIconic(hwnd) != 0 ? 9 /* SW_RESTORE */ : 5 /* SW_SHOW */,
    );
    setForeground(hwnd);
  } finally {
    malloc.free(cls);
    malloc.free(title);
  }
}
