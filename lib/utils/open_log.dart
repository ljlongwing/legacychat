// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:path_provider/path_provider.dart';

/// LJ fork: desktop has no logcat, so the [ChatOpen] timings (how long
/// opening a chat takes, and why/when it gets marked read) also go to
/// chat_open.log in the app's data folder.
abstract class OpenLog {
  static Future<File>? _file;

  static Future<File> _open() async => File(
    '${(await getApplicationSupportDirectory()).path}'
    '${Platform.pathSeparator}chat_open.log',
  );

  // One write at a time: overlapping appends garbled lines.
  static Future<void> _queue = Future.value();

  static Future<void> write(String line) {
    if (!PlatformInfos.isDesktop) return Future.value();
    final stamped = '${DateTime.now().toIso8601String()} $line\n';
    return _queue = _queue.then((_) => _append(stamped));
  }

  static Future<void> _append(String stamped) async {
    try {
      final file = await (_file ??= _open());
      // Small and self-cleaning: start over past 1 MB.
      final keep = await file.exists() && await file.length() < 1 << 20;
      await file.writeAsString(
        stamped,
        mode: keep ? FileMode.append : FileMode.write,
        flush: true,
      );
    } catch (_) {
      // Diagnostics only: never break the app over a log line.
    }
  }

  /// Desktop: log whenever the UI thread is blocked for over a second (a
  /// 100 ms timer that fires late), to find hangs users report.
  static void watchForStalls() {
    if (!PlatformInfos.isDesktop) return;
    final sw = Stopwatch()..start();
    var last = 0;
    Timer.periodic(const Duration(milliseconds: 100), (_) {
      final now = sw.elapsedMilliseconds;
      final gap = now - last;
      last = now;
      if (gap > 1000) write('[Stall] UI blocked for about ${gap - 100} ms');
    });
  }
}
