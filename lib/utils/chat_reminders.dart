// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/scheduled_messages.dart';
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

/// The reminders' own notification group: reading every message elsewhere
/// clears the message notifications, not these.
const reminderGroupKey = 'reminders';

typedef ChatNudge = ({
  String key,
  Room room,
  DateTime at,
  String title,
  String body,
});

String _keysOf(Client client) => 'reminder_${client.clientName}_';

ChatNudge _remindMe(Room room, DateTime at, L10n l10n) => (
  key: '${_keysOf(room.client)}${room.id}',
  room: room,
  at: at,
  title: AppSettings.appLockOn.value
      ? 'Chat reminder'
      : 'Reminder: ${room.getLocalizedDisplayname(MatrixLocals(l10n))}',
  body: 'You asked to be reminded about this chat',
);

/// What should pop up on this device after [now]: "Remind me" on a chat, and
/// "Send later" notes in a chat with nobody else in it. Your own messages
/// never notify, so without this such a note arrives silently.
List<ChatNudge> pendingNudges(Client client, L10n l10n, DateTime now) {
  final hide = AppSettings.appLockOn.value;
  final keys = _keysOf(client);
  return [
    for (final room in client.rooms) ...[
      if (room.remindAt case final at? when at.isAfter(now))
        _remindMe(room, at, l10n),
      if (room.summary.mJoinedMemberCount == 1 &&
          (room.summary.mInvitedMemberCount ?? 0) == 0)
        for (final note in room.scheduledMessages)
          if (note.at.isAfter(now))
            (
              key: '$keys${note.delayId}',
              room: room,
              at: note.at,
              title: hide
                  ? 'Note to yourself'
                  : room.getLocalizedDisplayname(MatrixLocals(l10n)),
              body: hide ? 'Open LegacyChat to read it' : note.body,
            ),
    ],
  ];
}

/// What this app run has scheduled, by key.
final _scheduled = <String, ChatNudge>{};

/// Their notifications were cancelled: the next sync schedules them again.
void forgetScheduledReminders() => _scheduled.clear();
final _firing = <String>{};

/// Runs on every sync. Schedules a system notification for each of
/// [pendingNudges] (Android and Windows show it even when the app is closed),
/// cancels ones that were cleared, and once a chat's reminder is due marks the
/// chat unread and clears it.
/// shortcut: one set or cleared on another device while this app isn't running
/// is missed or still pops up here once; fine for a personal nudge.
void handleChatReminders(Client client, L10n l10n) {
  final now = DateTime.now();
  final plugin = FlutterLocalNotificationsPlugin();
  for (final room in client.rooms) {
    final at = room.remindAt;
    if (at == null || at.isAfter(now) || !_firing.add(room.id)) continue;
    // Came due while the app was closed: Linux couldn't schedule it.
    final due = _remindMe(room, at, l10n);
    if (PlatformInfos.isLinux && !_scheduled.containsKey(due.key)) {
      _show(plugin, due, l10n);
    }
    room
        .setReminder(null)
        .then((_) => room.markUnread(true))
        .catchError((e) => Logs().w('Firing chat reminder failed', e))
        .whenComplete(() => _firing.remove(room.id));
  }
  final nudges = pendingNudges(client, l10n, now);
  for (final nudge in nudges) {
    if (_scheduled[nudge.key]?.at == nudge.at) continue;
    _scheduled[nudge.key] = nudge;
    if (PlatformInfos.isAndroid || PlatformInfos.isWindows) {
      _show(plugin, nudge, l10n, at: nudge.at);
    }
  }
  final wanted = {for (final nudge in nudges) nudge.key};
  final mine = _keysOf(client);
  for (final MapEntry(:key, value: nudge) in _scheduled.entries.toList()) {
    if (!key.startsWith(mine) || wanted.contains(key)) continue;
    _scheduled.remove(key);
    if (nudge.at.isAfter(now)) {
      plugin.cancel(id: key.hashCode);
    } else if (PlatformInfos.isLinux) {
      _show(plugin, nudge, l10n);
    }
  }
}

/// Shows [nudge] at the time [at], or now.
void _show(
  FlutterLocalNotificationsPlugin plugin,
  ChatNudge nudge,
  L10n l10n, {
  DateTime? at,
}) {
  final details = NotificationDetails(
    android: AndroidNotificationDetails(
      AppConfig.pushNotificationsChannelId,
      l10n.incomingMessages,
      groupKey: reminderGroupKey,
      styleInformation: BigTextStyleInformation(nudge.body),
    ),
    windows: const WindowsNotificationDetails(),
  );
  final payload = FluffyChatPushPayload(
    nudge.room.client.clientName,
    nudge.room.id,
    nudge.room.lastEvent?.eventId ?? '',
  ).toString();
  final id = nudge.key.hashCode;
  final done = at == null
      ? plugin.show(
          id: id,
          title: nudge.title,
          body: nudge.body,
          notificationDetails: details,
          payload: payload,
        )
      : plugin.zonedSchedule(
          id: id,
          title: nudge.title,
          body: nudge.body,
          // An absolute moment, so UTC needs no time zone database.
          scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          payload: payload,
        );
  done.catchError((e) => Logs().w('Chat reminder notification failed', e));
}
