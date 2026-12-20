// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: "Pop out" on Windows: the window shrinks to a small always-on-top
// chat in the corner of where it was; again restores it. One window, so the
// chat list hides at that width (FluffyChat's one-column layout).
// shortcut: not a second window (that needs a second engine and Matrix
// client); revisit if people want two chats open at once.

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

final class _Rect extends Struct {
  @Int32()
  external int left, top, right, bottom;
}

final poppedOut = ValueNotifier(false);
({int l, int t, int r, int b, bool maximized})? _saved;
final _user32 = DynamicLibrary.open('user32.dll');

int _hwnd() {
  final find = _user32
      .lookupFunction<
        IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
        int Function(Pointer<Utf16>, Pointer<Utf16>)
      >('FindWindowW');
  final cls = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final title = 'LegacyChat'.toNativeUtf16();
  try {
    return find(cls, title);
  } finally {
    malloc.free(cls);
    malloc.free(title);
  }
}

void togglePopOut() {
  if (!Platform.isWindows) return;
  final hwnd = _hwnd();
  if (hwnd == 0) return;
  final setPos = _user32
      .lookupFunction<
        Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
        int Function(int, int, int, int, int, int, int)
      >('SetWindowPos');
  final showWindow = _user32
      .lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
        'ShowWindow',
      );
  const topmost = -1, notopmost = -2, swRestore = 9, swMaximize = 3;
  final saved = _saved;
  if (poppedOut.value && saved != null) {
    setPos(
      hwnd,
      notopmost,
      saved.l,
      saved.t,
      saved.r - saved.l,
      saved.b - saved.t,
      0,
    );
    if (saved.maximized) showWindow(hwnd, swMaximize);
    poppedOut.value = false;
    return;
  }
  final getRect = _user32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<_Rect>),
        int Function(int, Pointer<_Rect>)
      >('GetWindowRect');
  final isZoomed = _user32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsZoomed');
  final dpi = _user32
      .lookupFunction<Uint32 Function(IntPtr), int Function(int)>(
        'GetDpiForWindow',
      );
  final maximized = isZoomed(hwnd) != 0;
  final rect = calloc<_Rect>();
  try {
    // The corner of the window as the user sees it (maximized or not)…
    getRect(hwnd, rect);
    final r = rect.ref;
    final corner = (x: r.right, y: r.bottom);
    // …but restore to the normal size, which a maximized window keeps.
    if (maximized) {
      showWindow(hwnd, swRestore);
      getRect(hwnd, rect);
    }
    _saved = (
      l: r.left,
      t: r.top,
      r: r.right,
      b: r.bottom,
      maximized: maximized,
    );
    final scale = dpi(hwnd) / 96;
    final w = (420 * scale).round(), h = (640 * scale).round();
    setPos(hwnd, topmost, corner.x - w, corner.y - h, w, h, 0);
  } finally {
    calloc.free(rect);
  }
  poppedOut.value = true;
}
