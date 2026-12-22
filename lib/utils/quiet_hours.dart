// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: per-device quiet hours, stored as minutes after midnight;
/// -1 = off. Mentions, keyword alerts (push "highlight") and chats set to
/// "Always notify" still come through.
bool inQuietHours(DateTime now, int from, int to) {
  if (from < 0 || to < 0 || from == to) return false;
  final m = now.hour * 60 + now.minute;
  // Overnight ranges (22:00-07:00) wrap past midnight.
  return from < to ? m >= from && m < to : m >= from || m < to;
}

bool quietNow(Client client, Event event) =>
    !event.room.alwaysNotify &&
    (inQuietHours(
          DateTime.now(),
          AppSettings.quietHoursFrom.value,
          AppSettings.quietHoursTo.value,
        ) ||
        // Favorites only: pinned chats (or a pinned merged chat) still ring.
        (AppSettings.favoritesOnly.value &&
            ![
              event.room,
              ...client.mergedWith(event.room.id),
            ].any((r) => r.isFavourite))) &&
    !client.pushruleEvaluator.match(event).highlight;
