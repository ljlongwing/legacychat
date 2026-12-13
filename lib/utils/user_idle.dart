import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// How long since the last keyboard/mouse input anywhere on this computer.
/// Windows only (GetLastInputInfo); null elsewhere or on failure.
Duration? systemIdleTime() {
  if (!Platform.isWindows) return null;
  final user32 = DynamicLibrary.open('user32.dll');
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final getLastInputInfo = user32
      .lookupFunction<
        Int32 Function(Pointer<Uint32>),
        int Function(Pointer<Uint32>)
      >('GetLastInputInfo');
  final getTickCount = kernel32
      .lookupFunction<Uint32 Function(), int Function()>('GetTickCount');
  // LASTINPUTINFO { UINT cbSize; DWORD dwTime; }
  final info = calloc<Uint32>(2);
  try {
    info[0] = 8;
    if (getLastInputInfo(info) == 0) return null;
    // Both are 32-bit tick counts; mask handles the 49-day wrap.
    return Duration(milliseconds: (getTickCount() - info[1]) & 0xFFFFFFFF);
  } finally {
    calloc.free(info);
  }
}
