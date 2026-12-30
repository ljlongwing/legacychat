// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

Future<void> cancelNotificationsOnSync(
  SyncUpdate syncUpdate,
  Client client,
  L10n l10n,
  FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
) async {
  final clientName = client.clientName;
  final userId = client.userID!;
  final newReadRoomIds = <String>{
    ...?syncUpdate.rooms?.join?.entries
        .where(
          (entry) =>
              (entry.value.ephemeral?.any(
                    (event) =>
                        event.type == 'm.receipt' &&
                        event.content.values.any(
                          (value) =>
                              value is Map<String, Object?> &&
                              (value
                                          .tryGetMap<String, Object?>('m.read')
                                          ?.keys
                                          .contains(userId) ==
                                      true ||
                                  value
                                          .tryGetMap<String, Object?>(
                                            'm.read.private',
                                          )
                                          ?.keys
                                          .contains(userId) ==
                                      true),
                        ),
                  ) ??
                  false) &&
              entry.value.unreadNotifications?.notificationCount == 0,
        )
        .map((entry) => entry.key)
        .toSet(),
    ...?syncUpdate.rooms?.leave?.keys,
    // LJ fork: just blocked or archived, here or on another device.
    ...?syncUpdate.rooms?.join?.entries
        .where(
          (entry) =>
              (entry.value.accountData?.isNotEmpty ?? false) &&
              (client.getRoomById(RoomId(entry.key))?.isHiddenFromInbox ??
                  false),
        )
        .map((entry) => entry.key),
  };
  if (newReadRoomIds.isEmpty) return;

  List<ActiveNotification>? activeNotifications;

  for (final roomId in newReadRoomIds) {
    if (PlatformInfos.isMacOS || PlatformInfos.isIOS || PlatformInfos.isWeb) {
      activeNotifications ??= await flutterLocalNotificationsPlugin
          .getActiveNotifications();
      for (final notification in activeNotifications) {
        final payload = FluffyChatPushPayload.fromString(
          notification.payload ?? '',
        );
        if (payload.clientName != clientName || payload.roomId != roomId) {
          continue;
        }
        final id = notification.id;
        // TODO: notifications from NSE have no id. How to clean them up?
        if (id == null) continue;
        await flutterLocalNotificationsPlugin.cancel(id: id);
      }
      continue;
    }
    final id = '${clientName}_$roomId'.hashCode;
    await flutterLocalNotificationsPlugin.cancel(id: id);
  }

  if (PlatformInfos.isAndroid) {
    await cancelOfflineTexts(
      newReadRoomIds.map((id) => client.getRoomById(RoomId(id))).nonNulls,
      flutterLocalNotificationsPlugin,
    );
    await updateSummaryNotification(
      clientName: clientName,
      flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
      l10n: l10n,
    );
  }
}

/// LJ fork: clears the "Offline texts" notifications (LocalSms.kt) of the chats
/// in [readRooms]; they have their own ids, not the chat's.
Future<void> cancelOfflineTexts(
  Iterable<Room> readRooms,
  FlutterLocalNotificationsPlugin plugin,
) async {
  final offline = (await plugin.getActiveNotifications()).where(
    (n) => n.id != null && n.channelId == 'offline_sms',
  );
  if (offline.isEmpty) return;
  for (final room in readRooms.where((r) => r.isSmsRoom)) {
    final numbers = room.smsNumbers.keys.toSet();
    for (final n in offline) {
      if (offlineTextIsFor(n.tag, numbers, group: !room.isDirectChat)) {
        await plugin.cancel(id: n.id!, tag: n.tag);
      }
    }
  }
}
