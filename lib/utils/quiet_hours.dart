// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: per-device quiet hours, stored as minutes after midnight;
/// -1 = off. Mentions and keyword alerts (push "highlight") still come through.
bool inQuietHours(DateTime now, int from, int to) {
  if (from < 0 || to < 0 || from == to) return false;
  final m = now.hour * 60 + now.minute;
  // Overnight ranges (22:00-07:00) wrap past midnight.
  return from < to ? m >= from && m < to : m >= from || m < to;
}

bool quietNow(Client client, Event event) =>
    inQuietHours(
      DateTime.now(),
      AppSettings.quietHoursFrom.value,
      AppSettings.quietHoursTo.value,
    ) &&
    !client.pushruleEvaluator.match(event).highlight;
