// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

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

  static Future<void> write(String line) async {
    if (!PlatformInfos.isDesktop) return;
    try {
      final file = await (_file ??= _open());
      // Small and self-cleaning: start over past 1 MB.
      final keep = await file.exists() && await file.length() < 1 << 20;
      await file.writeAsString(
        '${DateTime.now().toIso8601String()} $line\n',
        mode: keep ? FileMode.append : FileMode.write,
        flush: true,
      );
    } catch (_) {
      // Diagnostics only: never break the app over a log line.
    }
  }
}
