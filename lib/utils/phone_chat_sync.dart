// LJ fork: marking a Google Messages chat unread or muting it here does the
// same on the phone. Watches sync rather than each menu, so every screen
// (chat list, details, reminders) and every device is covered.

import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:matrix/matrix.dart';

abstract class PhoneChatSync {
  static final _started = <Client>{};

  static void start(Client client) {
    if (!_started.add(client)) return;
    Map<String, bool>? muted;
    client.onSync.stream.listen((update) {
      for (final MapEntry(key: roomId, value: room)
          in (update.rooms?.join ?? const <String, JoinedRoomUpdate>{})
              .entries) {
        final markedUnread = room.accountData?.any(
          (e) =>
              (e.type == 'm.marked_unread' ||
                  e.type == 'com.famedly.marked_unread') &&
              e.content['unread'] == true,
        );
        if (markedUnread == true) _run(client, roomId, 'mark_unread');
      }
      final now = {
        for (final r in client.rooms)
          if (r.isGoogleMessagesChat)
            r.id: r.pushRuleState != PushRuleState.notify,
      };
      final before = muted;
      muted = now;
      if (before == null ||
          update.accountData?.any((e) => e.type == 'm.push_rules') != true) {
        return;
      }
      now.forEach((id, m) {
        if (before[id] != null && before[id] != m) {
          _run(client, id, m ? 'mute' : 'unmute');
        }
      });
    });
  }

  static void _run(Client client, String roomId, String action) {
    client
        .getRoomById(RoomId(roomId))
        ?.phoneChatAction(action)
        .catchError(
          (Object e) => Logs().w('Phone chat action $action failed', e),
        );
  }
}
