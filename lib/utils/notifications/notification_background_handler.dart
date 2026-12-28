// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/outbox.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/signed_out_networks.dart';
import 'package:fluffychat/utils/verification_code.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_vodozemac/flutter_vodozemac.dart' as vod;
import 'package:go_router/go_router.dart';
import 'package:matrix/matrix.dart';

bool _vodInitialized = false;

extension NotificationResponseJson on NotificationResponse {
  String toJsonString() => jsonEncode({
    'type': notificationResponseType.name,
    'id': id,
    'actionId': actionId,
    'input': input,
    'payload': payload,
    'data': data,
  });

  static NotificationResponse fromJsonString(String jsonString) {
    final json = jsonDecode(jsonString) as Map<String, Object?>;
    return NotificationResponse(
      notificationResponseType: NotificationResponseType.values.singleWhere(
        (t) => t.name == json['type'],
      ),
      id: json['id'] as int?,
      actionId: json['actionId'] as String?,
      input: json['input'] as String?,
      payload: json['payload'] as String?,
      data: json['data'] as Map<String, dynamic>,
    );
  }
}

Future<void> waitForPushIsolateDone() async {
  if (IsolateNameServer.lookupPortByName(AppConfig.pushIsolatePortName) !=
      null) {
    Logs().i('Wait for Push Isolate to be done...');
    await Future.delayed(const Duration(milliseconds: 300));
  }
}

@pragma('vm:entry-point')
Future<void> notificationTapBackground(
  NotificationResponse notificationResponse,
) async {
  final sendPort = IsolateNameServer.lookupPortByName(
    AppConfig.mainIsolatePortName,
  );
  if (sendPort != null) {
    sendPort.send(notificationResponse.toJsonString());
    Logs().i('Notification tap sent to main isolate!');
    return;
  }
  // No main app running, so nothing is being read: no need to start it.
  if (notificationResponse.notificationResponseType ==
      NotificationResponseType.notificationDismissed) {
    return;
  }
  // No main app running: best effort with Flutter's clipboard.
  if (await _quickAction(notificationResponse)) return;
  Logs().i(
    'Main isolate no up - Create temporary client for notification tap intend!',
  );

  final pushIsolateReceivePort = ReceivePort();
  IsolateNameServer.registerPortWithName(
    pushIsolateReceivePort.sendPort,
    AppConfig.pushIsolatePortName,
  );

  if (!_vodInitialized) {
    await vod.init();
    _vodInitialized = true;
  }
  final store = await AppSettings.init();
  // LJ fork: offline 'mark as read' is queued, not lost.
  Outbox.init(store);

  final payload = FluffyChatPushPayload.fromString(
    notificationResponse.payload ?? '',
  );
  final clientName = payload.clientName;
  final client = clientName == null
      ? (await ClientManager.getClients(store: store, initialize: false)).first
      : (await ClientManager.createClient(clientName, store));
  await client.abortSync();
  await client.init(
    waitForFirstSync: false,
    waitUntilLoadCompletedLoaded: false,
  );

  if (!client.isLogged()) {
    throw Exception('Notification tab in background but not logged in!');
  }
  try {
    await notificationTap(notificationResponse, clients: [client]);
  } finally {
    await client.dispose(closeDatabase: false);
    pushIsolateReceivePort.sendPort.send('DONE');
    IsolateNameServer.removePortNameMapping(AppConfig.pushIsolatePortName);
  }
  return;
}

Future<void> notificationTap(
  NotificationResponse notificationResponse, {
  GoRouter? router,
  required List<Client> clients,
  L10n? l10n,
}) async {
  Logs().d(
    'Notification action handler started',
    notificationResponse.notificationResponseType.name,
  );
  if (await _quickAction(notificationResponse)) return;
  if (notificationResponse.payload == networksPayload) {
    router?.go('/rooms/settings/networks');
    return;
  }
  final payload = FluffyChatPushPayload.fromString(
    notificationResponse.payload ?? '',
  );
  final client =
      clients.firstWhereOrNull(
        (client) => client.clientName == payload.clientName,
      ) ??
      clients.first;

  updateSummaryNotification(
    flutterLocalNotificationsPlugin: FlutterLocalNotificationsPlugin(),
    clientName: client.clientName,
    l10n: await lookupL10n(PlatformDispatcher.instance.locale),
  );

  switch (notificationResponse.notificationResponseType) {
    case NotificationResponseType.selectedNotification:
      final roomId = payload.roomId;
      if (roomId == null) return;

      if (router == null) {
        Logs().v('Ignore select notification action in background mode');
        return;
      }
      Logs().v('Open room from notification tap', roomId);
      await ReadAloud.stop([roomId]);
      await client.roomsLoading;
      await client.accountDataLoading;
      if (client.getRoomById(RoomId(roomId)) == null) {
        await client
            .waitForRoomInSync(RoomId(roomId))
            .timeout(const Duration(seconds: 30));
      }
      router.go('/rooms/$roomId?client=${client.clientName}');
    case NotificationResponseType.selectedNotificationAction:
      final actionType = FluffyChatNotificationActions.values.singleWhereOrNull(
        (action) => action.name == notificationResponse.actionId,
      );
      if (actionType == null) {
        throw Exception('Selected notification with action but no action ID');
      }
      final roomId = payload.roomId;
      if (roomId == null) {
        throw Exception('Selected notification with action but no payload');
      }
      await client.roomsLoading;
      await client.accountDataLoading;
      await client.userDeviceKeysLoading;
      final room = client.getRoomById(RoomId(roomId));
      if (room == null) {
        throw Exception(
          'Selected notification with action but unknown room $roomId',
        );
      }
      switch (actionType) {
        case FluffyChatNotificationActions.markAsRead:
          await ReadAloud.stop([roomId]);
          await room.setReadMarker(
            EventId(payload.eventId ?? room.lastEvent!.eventId),
            mRead: payload.eventId ?? room.lastEvent!.eventId,
            public: AppSettings.sendPublicReadReceipts.value,
          );
        case FluffyChatNotificationActions.reply:
          final input = notificationResponse.input;
          if (input == null || input.isEmpty) {
            throw Exception(
              'Selected notification with reply action but without input',
            );
          }

          // LJ fork: no data -> text a 1:1 SMS chat directly.
          if (await _sentAsLocalSms(room, input)) break;
          // Stored as pending so a reply that fails offline is resent by
          // the outbox instead of being lost.
          await room.sendTextEvent(
            input,
            parseCommands: false,
            displayPendingEvent: true,
          );
        case FluffyChatNotificationActions.mute:
          await room.setPushRuleState(PushRuleState.mentionsOnly);
        case FluffyChatNotificationActions.open:
          router?.go('/rooms/$roomId?client=${client.clientName}');
        case FluffyChatNotificationActions.enterCall:
          router?.go('/rooms/$roomId?client=${client.clientName}&action=call');
      }
    case NotificationResponseType.notificationDismissed:
      if (payload.roomId case final roomId?) await ReadAloud.stop([roomId]);
  }
}

Future<bool> _sentAsLocalSms(Room room, String text) async {
  if (!LocalSms.enabled || !room.isSmsRoom) return false;
  final numbers = room.smsNumbers.values.toList();
  if (numbers.length != 1) return false;
  try {
    if (await LocalSms.online()) return false;
    await LocalSms.send(numbers.single, text);
    return true;
  } catch (e, s) {
    // e.g. app closed: the SMS channel only exists in the main app.
    Logs().w('Notification reply: offline SMS unavailable', e, s);
    return false;
  }
}

/// LJ fork: action id = prefix + the code itself (see push_helper).
const copyCodeActionPrefix = 'copyCode:';
const stopReadingAction = 'stopReading';

/// Buttons that need no account: true if [response] was one.
Future<bool> _quickAction(NotificationResponse response) async {
  final id = response.actionId;
  if (id == stopReadingAction) {
    await ReadAloud.stop();
    return true;
  }
  if (id == null || !id.startsWith(copyCodeActionPrefix)) return false;
  await VerificationCode.copy(id.substring(copyCodeActionPrefix.length));
  return true;
}

enum FluffyChatNotificationActions { markAsRead, reply, mute, open, enterCall }

/// iOS needs [foreground] because it suspends the app before the action ran.
DarwinNotificationCategory messageNotificationCategory(
  L10n l10n, {
  bool foreground = false,
}) {
  final options = {if (foreground) DarwinNotificationActionOption.foreground};
  return DarwinNotificationCategory(
    'message',
    options: {DarwinNotificationCategoryOption.hiddenPreviewShowTitle},
    actions: [
      DarwinNotificationAction.text(
        FluffyChatNotificationActions.reply.name,
        l10n.reply,
        buttonTitle: l10n.reply,
        placeholder: l10n.writeAMessage,
        options: options,
      ),
      DarwinNotificationAction.plain(
        FluffyChatNotificationActions.markAsRead.name,
        l10n.markAsRead,
        options: options,
      ),
      DarwinNotificationAction.plain(
        FluffyChatNotificationActions.mute.name,
        l10n.mute,
        options: options,
      ),
    ],
  );
}
