// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';
import 'package:timezone/timezone.dart' as tz;

/// LJ fork: "Remind me" on a chat. Unlike snooze, the chat stays where it
/// is; at the chosen time each device shows a notification and the chat is
/// marked unread. Kept in room account data, so every device knows.
const _reminderKey = 'tech.mylegacy.reminder';

extension ChatReminder on Room {
  DateTime? get remindAt {
    final ms = roomAccountData[_reminderKey]?.content.tryGet<int>('at');
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// null clears the reminder.
  Future<void> setReminder(DateTime? at) => client.setAccountDataPerRoom(
    client.userID!,
    id,
    _reminderKey,
    at == null ? {} : {'at': at.millisecondsSinceEpoch},
  );
}

int _notificationId(Room room) =>
    'reminder_${room.client.clientName}_${room.id}'.hashCode;

/// What this app run has scheduled, room id -> time.
final _scheduled = <String, DateTime>{};
final _firing = <String>{};

/// Runs on every sync. Schedules a system notification for each reminder
/// (Android and Windows show it even when the app is closed), cancels ones
/// that were cleared, and once a reminder is due marks the chat unread and
/// clears it.
/// shortcut: a reminder cleared on another device while this app isn't
/// running still pops up here once; fine for a personal nudge.
void handleChatReminders(Client client, L10n l10n) {
  final now = DateTime.now();
  final plugin = FlutterLocalNotificationsPlugin();
  final seen = <String>{};
  for (final room in client.rooms) {
    final at = room.remindAt;
    if (at == null) continue;
    seen.add(room.id);
    if (!at.isAfter(now)) {
      if (!_firing.add(room.id)) continue;
      _scheduled.remove(room.id);
      room
          .setReminder(null)
          .then((_) => room.markUnread(true))
          .catchError((e) => Logs().w('Firing chat reminder failed', e))
          .whenComplete(() => _firing.remove(room.id));
      // Linux can't schedule ahead: show it now.
      if (PlatformInfos.isLinux) _show(plugin, room, l10n, null);
      continue;
    }
    if (_scheduled[room.id] == at) continue;
    _scheduled[room.id] = at;
    if (PlatformInfos.isAndroid || PlatformInfos.isWindows) {
      _show(plugin, room, l10n, at);
    }
  }
  for (final roomId in _scheduled.keys.toList()) {
    if (seen.contains(roomId)) continue;
    _scheduled.remove(roomId);
    final room = client.getRoomById(RoomId(roomId));
    if (room != null) plugin.cancel(id: _notificationId(room));
  }
}

void _show(
  FlutterLocalNotificationsPlugin plugin,
  Room room,
  L10n l10n,
  DateTime? at,
) {
  final title = 'Reminder: ${room.getLocalizedDisplayname(MatrixLocals(l10n))}';
  const body = 'You asked to be reminded about this chat';
  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      AppConfig.pushNotificationsChannelId,
      l10n.incomingMessages,
    ),
    windows: const WindowsNotificationDetails(),
  );
  final payload = FluffyChatPushPayload(
    room.client.clientName,
    room.id,
    room.lastEvent?.eventId ?? '',
  ).toString();
  final id = _notificationId(room);
  final done = at == null
      ? plugin.show(
          id: id,
          title: title,
          body: body,
          notificationDetails: details,
          payload: payload,
        )
      : plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          // An absolute moment, so UTC needs no time zone database.
          scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
          notificationDetails: details,
          // No exact-alarm permission needed; Android may delay it a little.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
  done.catchError((e) => Logs().w('Chat reminder notification failed', e));
}
