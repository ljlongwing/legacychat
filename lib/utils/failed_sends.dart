import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// LJ fork: remembers, per chat, that my newest message did not go out
/// (not sent from this device, or the network refused it). The chat list
/// shows a red (!) until a newer message of mine is sent or the network
/// reports success after all, and a notification pops up once per failure.
class FailedSends {
  static const _key = 'io.github.ljlongwing.failed_sends';
  static SharedPreferences? _store;

  static void init(SharedPreferences store) => _store = store;

  static String _roomKey(Room room) => '${room.client.clientName}|${room.id}';

  static Map<String, dynamic> _all() {
    final raw = _store?.getString(_key);
    return raw == null ? {} : Map<String, dynamic>.from(jsonDecode(raw));
  }

  static bool has(Room room) => (_all()[_roomKey(room)] as Map?)?['e'] != null;

  /// One chat's entry: `e` failed event id, `f` its time, `ok` time of my
  /// newest message known to have gone out. Returns the new entry and
  /// whether this is a new failure.
  static (Map<String, dynamic>, bool) update(
    Map<String, dynamic>? entry,
    String eventId,
    int ts, {
    required bool failed,
    bool confirmsEvent = false,
  }) {
    final e = Map<String, dynamic>.from(entry ?? {});
    final ok = (e['ok'] as int?) ?? 0;
    if (failed) {
      // An older message failing after a newer one went out doesn't count.
      if (ok > ts || e['e'] == eventId) return (e, false);
      return ({...e, 'e': eventId, 'f': ts}, true);
    }
    if (e['e'] != null &&
        ((confirmsEvent && e['e'] == eventId) || ts > (e['f'] as int))) {
      e.remove('e');
      e.remove('f');
    }
    if (ts > ok) e['ok'] = ts;
    return (e, false);
  }

  static Future<bool> _record(
    Room room,
    String eventId,
    int ts, {
    required bool failed,
    bool confirmsEvent = false,
  }) async {
    final all = _all();
    final key = _roomKey(room);
    final (entry, isNew) = update(
      all[key] as Map<String, dynamic>?,
      eventId,
      ts,
      failed: failed,
      confirmsEvent: confirmsEvent,
    );
    all[key] = entry;
    await _store?.setString(_key, jsonEncode(all));
    return isNew;
  }

  /// [watching]: the chat is open on screen right now (no notification).
  static StreamSubscription<Event> attach(
    Client client,
    bool Function(String roomId) watching,
  ) => client.onTimelineEvent.stream.listen((event) async {
    try {
      await _handle(client, event, watching);
    } catch (e, s) {
      Logs().w('FailedSends: could not handle ${event.eventId}', e, s);
    }
  });

  static Future<void> _handle(
    Client client,
    Event event,
    bool Function(String roomId) watching,
  ) async {
    final room = event.room;
    final me = client.userID;
    if (event.senderId == me &&
        (event.type == EventTypes.Message ||
            event.type == EventTypes.Sticker)) {
      if (event.status.isError) {
        if (await _record(
          room,
          event.eventId,
          event.originServerTs.millisecondsSinceEpoch,
          failed: true,
        )) {
          _notify(
            room,
            "Couldn't send your message",
            watching,
            event.originServerTs,
          );
        }
      } else if (event.status.isSent) {
        await _record(
          room,
          event.eventId,
          event.originServerTs.millisecondsSinceEpoch,
          failed: false,
        );
      }
      return;
    }

    // The bridge's verdict on one of my messages: a status event, or the
    // "Your message was not bridged" notice replying to it.
    String? target;
    bool? failed;
    String? reason;
    if (event.type == bridgeSendStatusType) {
      final status = BridgeSendStatus.fromContent(event.content);
      if (status == null) return;
      target = event.relationshipEventId;
      failed = status.state == BridgeSendState.failed;
      reason = status.message;
    } else if (event.messageType == MessageTypes.Notice &&
        event.body.contains('Your message was not bridged')) {
      target = event.content
          .tryGetMap<String, Object?>('m.relates_to')
          ?.tryGetMap<String, Object?>('m.in_reply_to')
          ?.tryGet<String>('event_id');
      failed = true;
      reason = event.body;
    }
    if (target == null || failed == null) return;
    final original = await room.getEventById(EventId(target));
    if (original == null || original.senderId != me) return;
    final isNew = await _record(
      room,
      target,
      original.originServerTs.millisecondsSinceEpoch,
      failed: failed,
      confirmsEvent: true,
    );
    if (isNew) {
      _notify(
        room,
        reason ?? 'The network did not take your message',
        watching,
        event.originServerTs,
      );
    }
  }

  static void _notify(
    Room room,
    String body,
    bool Function(String roomId) watching,
    DateTime when,
  ) {
    // Old failures seen again (first sync, catching up) don't pop up.
    if (watching(room.id) ||
        DateTime.now().difference(when) > const Duration(minutes: 10)) {
      return;
    }
    FlutterLocalNotificationsPlugin()
        .show(
          // Its own id per chat, apart from the chat's message notifications.
          id: '${room.id}|failed'.hashCode,
          title: AppSettings.appLockOn.value
              ? 'A message was not sent'
              : 'Not sent: ${room.getLocalizedDisplayname()}',
          body: AppSettings.appLockOn.value
              ? 'Open LegacyChat to see it'
              : body,
          notificationDetails: const NotificationDetails(
            android: AndroidNotificationDetails(
              AppConfig.pushNotificationsChannelId,
              'Incoming messages',
            ),
            windows: WindowsNotificationDetails(),
          ),
          payload: FluffyChatPushPayload(
            room.client.clientName,
            room.id,
            room.lastEvent?.eventId ?? '',
          ).toString(),
        )
        .catchError((e) => Logs().w('FailedSends: notification failed', e));
  }
}
