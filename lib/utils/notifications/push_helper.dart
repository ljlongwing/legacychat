// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/ios_tapback.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/notifications/background_catch_up.dart';
import 'package:fluffychat/utils/notifications/call_kit_params.dart';
import 'package:fluffychat/utils/notifications/cancel_notifications_on_sync.dart';
import 'package:fluffychat/utils/notifications/notification_avatar_extension.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/quick_reply_popup.dart';
import 'package:fluffychat/utils/quiet_hours.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/start_push_foreground_service.dart';
import 'package:fluffychat/utils/verification_code.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_new_badger/flutter_new_badger.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

final Map<String, DateTime> lastReceivedPushNotification = {};

final _pushLock = Lock();

Future<void> pushHelper(
  PushNotification notification, {
  List<Client>? clients,
  L10n? l10n,
  String? activeRoomId,
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
}) async {
  if (clients != null) unawaited(catchUpInBackground(clients));
  l10n ??= await lookupL10n(PlatformDispatcher.instance.locale);

  try {
    await _pushLock.synchronized(
      () => _tryPushHelper(
        notification,
        clients: clients,
        l10n: l10n,
        activeRoomId: activeRoomId,
        flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
      ).timeout(const Duration(seconds: 30)),
    );
  } catch (e, s) {
    if (e.toString() == 'Exception: Client is not logged in.') {
      Logs().w('Ignore push notification, when not logged in', e);
      return;
    }
    // Event was redacted or is not accessible anymore.
    if (e.toString() ==
        'Exception: Unable to find event for this push notification!') {
      Logs().w('Ignore push notification for unavailable event', e);
      return;
    }
    if (PlatformInfos.isAndroid &&
        e is! TimeoutException &&
        e is! IOException &&
        e is! http.ClientException &&
        e is! MatrixException) {
      Logs().e('Push Helper has crashed! Writing into temporary file...', e, s);
      final store = await SharedPreferences.getInstance();
      await store.setStringList(AppConfig.pushHelperCrashReportKey, [
        e.toString(),
        s.toString(),
      ]);
    }

    if (notification.roomId != null) {
      await _showWithoutDetails(
        notification,
        l10n,
        flutterLocalNotificationsPlugin,
      );
    }
    if (e is TimeoutException ||
        e is IOException ||
        e is http.ClientException) {
      return;
    }
    rethrow;
  } finally {
    if (!_pushLock.locked) ForegroundServices.stopService('background_push');
  }
}

const _stopReadingButton = AndroidNotificationAction(
  stopReadingAction,
  'Stop reading',
  cancelNotification: false,
);

/// "New message in LegacyChat": for one that couldn't be loaded, and for all of
/// them with the app lock on. Then there is no Reply button either, as that
/// would send without the PIN.
Future<void> _showWithoutDetails(
  PushNotification notification,
  L10n l10n,
  FlutterLocalNotificationsPlugin plugin, {
  String? channelId,
  String? channelName,
  String? payload,
  bool reading = false,
}) => plugin.show(
  id: notification.notificationId,
  title: l10n.newMessageInFluffyChat,
  body: l10n.openAppToReadMessages,
  payload: payload,
  notificationDetails: NotificationDetails(
    iOS: DarwinNotificationDetails(
      sound: 'notification.caf',
      threadIdentifier: '${notification.clientName}_${notification.roomId}',
      categoryIdentifier: AppSettings.appLockOn.value ? null : 'message',
    ),
    android: AndroidNotificationDetails(
      channelId ?? AppConfig.pushNotificationsChannelId,
      channelName ?? l10n.incomingMessages,
      number: notification.counts?.unread,
      ticker: l10n.unreadChatsInApp(
        AppSettings.applicationName.value,
        (notification.counts?.unread ?? 0).toString(),
      ),
      importance: Importance.high,
      priority: Priority.max,
      // Android shows the chat's name and picture with its shortcut.
      shortcutId: AppSettings.appLockOn.value ? null : notification.roomId,
      category: AndroidNotificationCategory.message,
      groupKey: notification.clientName,
      visibility: .private,
      dismissIsolate: reading ? NotificationDismissedIsolate.background : null,
      actions: reading ? const [_stopReadingButton] : null,
    ),
  ),
);

/// LJ fork: a chat's new key often lands just after the push for the first
/// message using it, so try again for up to 4 seconds before giving up and
/// showing "New message in LegacyChat".
Future<Event> decryptOnceKeyArrives(
  Event event,
  Future<Event> Function(Event) decrypt, {
  Duration gap = const Duration(milliseconds: 250),
}) async {
  for (var i = 0; i < 16 && event.canRequestSessionKey; i++) {
    await Future.delayed(gap);
    event = await decrypt(event);
  }
  return event;
}

Future<void> _tryPushHelper(
  PushNotification notification, {
  List<Client>? clients,
  L10n? l10n,
  String? activeRoomId,
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
}) async {
  final isBackgroundMessage = clients == null;
  Logs().v(
    'Push helper has been started (background=$isBackgroundMessage).',
    notification.toJson(),
  );

  final clientName = notification.clientName;
  final store = await AppSettings.init();

  final client = clientName == null
      ? (clients?.first ??
            (await ClientManager.getClients(
              initialize: false,
              store: store,
            )).first)
      : (clients?.firstWhereOrNull(
              (client) => client.clientName == clientName,
            ) ??
            await ClientManager.createClient(clientName, store));

  lastReceivedPushNotification[client.clientName] = DateTime.now();

  l10n ??= await L10n.delegate.load(PlatformDispatcher.instance.locale);

  Logs().v('Load event...');
  var event = await client.getEventByPushNotification(
    notification,
    storeInDatabase: false,
  );
  if (client.encryption case final encryption? when event != null) {
    event = await decryptOnceKeyArrives(event, encryption.decryptRoomEvent);
  }

  updateAppBadge(notification.counts?.unread ?? 0);

  if (event == null) {
    Logs().v('Notification is a clearing indicator.');
    if (client.syncPending) return;
    if (clients?.length == 1 && (notification.counts?.unread == 0)) {
      // Not cancelAll: that also deletes the reminders still to come.
      for (final n
          in await flutterLocalNotificationsPlugin.getActiveNotifications()) {
        if (n.id case final id? when n.groupKey != reminderGroupKey) {
          await flutterLocalNotificationsPlugin.cancel(id: id, tag: n.tag);
        }
      }
    } else {
      // Make sure client is fully loaded and synced before dismiss notifications:
      await client.roomsLoading;
      await client
          .oneShotSync()
          .timeout(const Duration(seconds: 8))
          .catchError((_) => null);
      await cancelNotificationsOnSync(
        client.onSync.value!,
        client,
        l10n,
        flutterLocalNotificationsPlugin,
      );
      // LJ fork: the read receipt may have come in an earlier sync, so also
      // clear every chat that has nothing unread now (read on another device).
      if (PlatformInfos.isAndroid) {
        for (final room in client.rooms) {
          if (room.notificationCount == 0) {
            await flutterLocalNotificationsPlugin.cancel(
              id: '${clientName}_${room.id}'.hashCode,
            );
          }
        }
        await cancelOfflineTexts(
          client.rooms.where((room) => room.notificationCount == 0),
          flutterLocalNotificationsPlugin,
        );
      }
    }
    return;
  }

  Logs().v('Push helper got notification event of type ${event.type}.');

  if (!client.pushruleEvaluator.match(event).notify) {
    Logs().i('Push helper: filtered by client-side push rules.');
    return;
  }

  if (!AppSettings.deviceNotifications.value) {
    Logs().i('Push helper: notifications are off on this device.');
    return;
  }
  if (quietNow(client, event)) {
    Logs().i('Push helper: quiet hours on this device.');
    return;
  }

  if (isTooOldToNotify(event)) {
    Logs().i('Push helper: skipping notification for old (backfilled) event.');
    return;
  }

  if (event.type == RtcNotificationContent.eventType &&
      event.tryParseRtcNotificationContent()?.notificationType == .ring &&
      PlatformInfos.isMobile) {
    _showIncomingCall(event, l10n);
    return;
  }

  // LJ fork: driving mode; also speaks when that chat is open on screen.
  final reading =
      PlatformInfos.isAndroid && await ReadAloud.autoRead(event, l10n);

  if (notification.roomId != null &&
      event.room.contactRoomIds.contains(activeRoomId) &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
    Logs().v('Room is in foreground. Stop push helper here.');
    return;
  }

  final matrixLocals = MatrixLocals(l10n);

  final roomName = event.room.getLocalizedDisplayname(matrixLocals);

  // LJ fork: each bridged network has its own channel (own sound).
  // A contact with an own sound or "Always notify" has one too.
  final chatChannel = PlatformInfos.isAndroid
      ? await NetworkSounds.androidChatChannelFor(event.room).catchError((e) {
          // Better the normal sound than no notification.
          Logs().w('No own channel for this chat', e);
          return null;
        })
      : null;
  final networkChannel = await NetworkSounds.androidChannelFor(event.room);
  final channelId =
      chatChannel ?? networkChannel ?? AppConfig.pushNotificationsChannelId;
  final channelName = chatChannel != null
      ? roomName
      : networkChannel == null
      ? l10n.incomingMessages
      : '${NetworkSounds.networkOf(event.room)} messages';
  final payload = FluffyChatPushPayload(
    client.clientName,
    event.room.id,
    event.eventId,
  ).toString();

  if (AppSettings.appLockOn.value) {
    await _showWithoutDetails(
      notification,
      l10n,
      flutterLocalNotificationsPlugin,
      channelId: channelId,
      channelName: channelName,
      payload: payload,
      reading: reading,
    );
    if (PlatformInfos.isAndroid) {
      await updateSummaryNotification(
        clientName: client.clientName,
        l10n: l10n,
        flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
      );
    }
    return;
  }

  // Calculate the body (LJ fork: a reaction sent as text reads as one,
  // not as the whole quoted message again).
  final tapback =
      event.type == EventTypes.Message && event.messageType == MessageTypes.Text
      ? parseIosTapback(event.body)
      : null;
  final body = event.type == EventTypes.Encrypted
      ? l10n.newMessageInFluffyChat
      : tapback != null
      ? tapbackLine(tapback)
      : event.calcLocalizedBody(
          matrixLocals,
          plaintextBody: true,
          hideReply: true,
          hideEdit: true,
          removeMarkdown: true,
        );

  // LJ fork: pictures (camera alerts etc.) show in the notification itself.
  final picture = PlatformInfos.isAndroid
      ? await _tryNotificationPicture(event)
      : null;

  // The person object for the android message style notification
  final avatar = event.room.avatar;
  final senderAvatar = event.room.isDirectChat
      ? avatar
      : event.senderFromMemoryOrFallback.avatarUrl;

  final ownUser = event.room.unsafeGetUserFromMemoryOrFallback(client.userID!);

  final userAvatarFile = await client.tryDownloadNotificationAvatar(
    ownUser.avatarUrl,
  );
  final roomAvatarFile = await client.tryDownloadNotificationAvatar(avatar);
  final senderAvatarFile = await client.tryDownloadNotificationAvatar(
    senderAvatar,
  );

  final id = '${client.clientName}_${notification.roomId}'.hashCode;

  final senderName = event.senderFromMemoryOrFallback.calcDisplayname();
  // Show notification

  final newMessage = Message(
    body,
    event.originServerTs,
    Person(
      bot: event.messageType == MessageTypes.Notice,
      key: event.senderId,
      name: senderName,
      icon: senderAvatarFile == null
          ? null
          : ByteArrayAndroidIcon(senderAvatarFile),
    ),
  );

  final messagingStyleInformation = PlatformInfos.isAndroid
      ? await AndroidFlutterLocalNotificationsPlugin()
            .getActiveNotificationMessagingStyle(id: id)
      : null;
  messagingStyleInformation?.messages?.add(newMessage);

  final androidPlatformChannelSpecifics = AndroidNotificationDetails(
    channelId,
    channelName,
    number: notification.counts?.unread,
    category: AndroidNotificationCategory.message,
    shortcutId: event.room.id,
    styleInformation: picture != null
        ? BigPictureStyleInformation(
            ByteArrayAndroidBitmap(picture),
            largeIcon: senderAvatarFile == null
                ? null
                : ByteArrayAndroidBitmap(senderAvatarFile),
            contentTitle: event.room.isDirectChat
                ? senderName
                : '$senderName · $roomName',
            summaryText: body,
            hideExpandedLargeIcon: true,
          )
        : messagingStyleInformation ??
              MessagingStyleInformation(
                Person(
                  name: ownUser.calcDisplayname(),
                  icon: userAvatarFile == null
                      ? null
                      : ByteArrayAndroidIcon(userAvatarFile),
                  key: event.room.client.userID,
                ),
                conversationTitle: event.room.isDirectChat ? null : roomName,
                groupConversation: !event.room.isDirectChat,
                messages: [newMessage],
              ),
    ticker: event.room.isDirectChat
        ? body
        : l10n.senderMessage(senderName, body),
    importance: Importance.high,
    priority: Priority.max,
    groupKey: client.clientName,
    visibility: .private,
    // Dismissing it, on a watch too, stops the reading. Not `main`: the plugin
    // loses track of the app once any notification button was used.
    dismissIsolate: reading ? NotificationDismissedIsolate.background : null,
    actions: switch (event.type) {
      EventTypes.Message ||
      EventTypes.Encrypted ||
      EventTypes.Sticker => <AndroidNotificationAction>[
        if (VerificationCode.find(body) case final code?)
          AndroidNotificationAction(
            '$copyCodeActionPrefix$code',
            'Copy $code',
            cancelNotification: false,
          ),
        // Android shows three buttons, so this takes Mute's place.
        if (reading) _stopReadingButton,
        AndroidNotificationAction(
          FluffyChatNotificationActions.reply.name,
          l10n.reply,
          inputs: [AndroidNotificationActionInput(label: l10n.writeAMessage)],
          allowGeneratedReplies: true,
          semanticAction: SemanticAction.reply,
        ),
        AndroidNotificationAction(
          FluffyChatNotificationActions.markAsRead.name,
          l10n.markAsRead,
          semanticAction: SemanticAction.markAsRead,
        ),
        if (!reading)
          AndroidNotificationAction(
            FluffyChatNotificationActions.mute.name,
            l10n.mute,
            semanticAction: SemanticAction.mute,
          ),
      ],
      RtcNotificationContent.eventType => [
        AndroidNotificationAction(
          FluffyChatNotificationActions.enterCall.name,
          l10n.enterCall,
          semanticAction: SemanticAction.call,
        ),
      ],
      _ => null,
    },
  );
  final iOSAttachmentPath = PlatformInfos.isIOS
      ? await client.getIosNotificationAvatar(event.room.avatar)
      : null;
  final iOSPlatformChannelSpecifics = DarwinNotificationDetails(
    sound: 'notification.caf',
    threadIdentifier: '${notification.clientName}_${notification.roomId}',
    categoryIdentifier: 'message',
    attachments: iOSAttachmentPath == null
        ? null
        : [
            DarwinNotificationAttachment(
              iOSAttachmentPath,
              identifier: 'image',
            ),
          ],
  );
  final platformChannelSpecifics = NotificationDetails(
    android: androidPlatformChannelSpecifics,
    iOS: iOSPlatformChannelSpecifics,
  );

  final title = event.room.getLocalizedDisplayname(MatrixLocals(l10n));

  if (PlatformInfos.isAndroid && messagingStyleInformation == null) {
    await _setShortcut(event, l10n, title, roomAvatarFile);
  }

  final needsTitleAndBody = !PlatformInfos.isAndroid || picture != null;

  await flutterLocalNotificationsPlugin.show(
    id: notification.notificationId,
    title: needsTitleAndBody ? title : null,
    body: needsTitleAndBody ? body : null,
    notificationDetails: platformChannelSpecifics,
    payload: payload,
  );

  // LJ fork: quick-reply popup over other apps (native side decides if now is OK).
  if (PlatformInfos.isAndroid &&
      AppSettings.quickReplyPopup.value &&
      {
        EventTypes.Message,
        EventTypes.Encrypted,
        EventTypes.Sticker,
      }.contains(event.type)) {
    final network = NetworkSounds.networkOf(event.room);
    await QuickReplyPopup.show(
      id: notification.notificationId,
      title: event.room.isDirectChat ? senderName : roomName,
      subtitle: network ?? '',
      body: event.room.isDirectChat ? body : '$senderName: $body',
      avatar: event.room.isDirectChat ? senderAvatarFile : roomAvatarFile,
    );
  }

  // Send summary notification on Android
  if (PlatformInfos.isAndroid) {
    await updateSummaryNotification(
      clientName: client.clientName,
      l10n: l10n,
      flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
    );
  }
  Logs().v('Push helper has been completed!');
}

/// Image/sticker bytes small enough for a notification, or null.
Future<Uint8List?> _tryNotificationPicture(Event event) async {
  if (event.messageType != MessageTypes.Image &&
      event.type != EventTypes.Sticker) {
    return null;
  }
  try {
    final file = await event
        .downloadAndDecryptAttachment(getThumbnail: event.hasThumbnail)
        .timeout(const Duration(seconds: 10));
    var bytes = file.bytes;
    // Notification bitmaps travel through Binder; keep them small.
    if (bytes.length > 512 * 1024) {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      bytes = img.encodeJpg(
        decoded.width > 800 ? img.copyResize(decoded, width: 800) : decoded,
        quality: 80,
      );
    }
    return bytes;
  } catch (e, s) {
    Logs().w('Unable to load notification picture', e, s);
    return null;
  }
}

void updateAppBadge(int unreadCount) {
  if (PlatformInfos.isAndroid || PlatformInfos.isMacOS || PlatformInfos.isIOS) {
    if (unreadCount == 0) {
      FlutterNewBadger.removeBadge();
    } else {
      FlutterNewBadger.setBadge(unreadCount);
    }
    return;
  }
}

Future<void> updateSummaryNotification({
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
  required String clientName,
  required L10n l10n,
}) async {
  final activeNotifications =
      (await flutterLocalNotificationsPlugin.getActiveNotifications())
          .where((n) => n.groupKey == clientName && n.id != clientName.hashCode)
          .toList();

  if (activeNotifications.isEmpty) {
    await flutterLocalNotificationsPlugin.cancel(id: clientName.hashCode);
    return;
  }

  if (activeNotifications.any(
    (notification) => notification.id == clientName.hashCode,
  )) {
    // Already have a visible summary notification!
    return;
  }

  await flutterLocalNotificationsPlugin.show(
    id: clientName.hashCode,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        AppConfig.pushNotificationsChannelId,
        l10n.incomingMessages,
        groupKey: clientName,
        setAsGroupSummary: true,
        styleInformation: InboxStyleInformation(
          activeNotifications.map((n) => n.body ?? '').toList(),
        ),
        autoCancel: false,
        silent: true,
        visibility: .private,
      ),
    ),
  );
}

class FluffyChatPushPayload {
  final String? clientName, roomId, eventId;

  FluffyChatPushPayload(this.clientName, this.roomId, this.eventId);

  factory FluffyChatPushPayload.fromString(String payload) {
    final parts = payload.split('|');
    if (parts.length != 3) {
      return FluffyChatPushPayload(null, null, null);
    }
    return FluffyChatPushPayload(parts.first, parts[1], parts[2]);
  }

  @override
  String toString() => '$clientName|$roomId|$eventId';
}

/// Creates a shortcut for Android platform but does not block displaying the
/// notification. This is optional but provides a nicer view of the
/// notification popup.
Future<void> _setShortcut(
  Event event,
  L10n l10n,
  String title,
  Uint8List? avatarFile,
) async {
  final flutterShortcuts = FlutterShortcuts();
  await flutterShortcuts.initialize(debug: !kReleaseMode);
  await flutterShortcuts.pushShortcutItem(
    shortcut: ShortcutItem(
      id: event.room.id,
      action: AppConfig.inviteLinkPrefix + event.room.id,
      shortLabel: title,
      conversationShortcut: true,
      icon: avatarFile == null ? null : base64Encode(avatarFile),
      shortcutIconAsset: avatarFile == null
          ? ShortcutIconAsset.androidAsset
          : ShortcutIconAsset.memoryAsset,
      isImportant: event.room.isFavourite,
    ),
  );
}

extension on PushNotification {
  String? get clientName =>
      devices?.firstOrNull?.data?.tryGet<String>('client_name');
  int get notificationId {
    final roomId = this.roomId;
    if (roomId == null) return 0;
    final clientName = this.clientName;
    if (PlatformInfos.isCupertinoStyle) {
      return '${clientName}_${roomId}_$eventId'.hashCode;
    }
    if (clientName == null) return roomId.hashCode;
    return '${clientName}_$roomId'.hashCode;
  }
}

Future<void> _showIncomingCall(Event event, L10n l10n) async {
  final callId = '${event.room.id}|${event.room.client.clientName}';
  final activeCalls = await FlutterCallkitIncoming.activeCalls();
  if (activeCalls.any((call) => call.id == callId)) {
    Logs().d(
      'Call with this ID is already active. Ignoring this Push Notification...',
      callId,
    );
    return;
  }
  final intentStr = event.content.tryGet<String>('m.call.intent');
  final intent =
      MatrixRtcCallIntent.values.singleWhereOrNull(
        (i) => i.name == intentStr,
      ) ??
      .video;
  final timeout =
      event.tryParseRtcNotificationContent()?.lifetime ??
      RtcNotificationContent.defaultLifetime;
  final params = await buildFluffyChatCallKitParams(
    event.room,
    l10n: l10n,
    intent: intent,
    timeout: timeout,
  );
  final timeoutDateTime = DateTime.now().add(timeout);
  await FlutterCallkitIncoming.showCallkitIncoming(params);

  while (DateTime.now().isBefore(timeoutDateTime)) {
    await event.room.client.oneShotSync();
    if (!event.room.hasActiveMatrixRtcCall) {
      Logs().i('The other party has ended the call');
      await FlutterCallkitIncoming.endCall(params.id);
      break;
    }
    if (event.room.ownMatrixRtcMembership != null) {
      Logs().d('User has joined the call.');
      break;
    }
    if (event.room.getActiveMatrixRtcMembers().any(
      (member) =>
          member.senderId == event.room.client.userID! &&
          member.deviceId != event.room.client.deviceID!,
    )) {
      Logs().i('User has accepted the call on a different device');
      await FlutterCallkitIncoming.endCall(params.id);
      break;
    }
  }
}
