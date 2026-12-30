// LJ fork: chat actions a mautrix bridge offers (block, block & report spam,
// delete the chat on the network). The bridge says which ones a chat
// supports in its com.beeper.room_features state; the action itself is an
// event sent to the chat, which the bridge carries out on the network.

import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:matrix/matrix.dart';

import 'room_bridge_extension.dart';
import 'room_hide_extension.dart';

const blockUserEventType = 'com.beeper.block_user';
const deleteChatEventType = 'com.beeper.delete_chat';

/// Event types the bridge consumes; never shown in the timeline.
const bridgeActionEventTypes = {blockUserEventType, deleteChatEventType};

const _blockedKey = 'tech.mylegacy.blocked';

extension BridgeChatActions on Room {
  // Bridges key it by "<server>/<bridge>", not "".
  Map<String, Object?> get _features =>
      states['com.beeper.room_features']?.values.firstOrNull?.content ??
      const {};

  bool get canBlockUser => _features['block_user'] == true;
  bool get canReportSpam => _features['report_spam'] == true;
  bool get canDeleteChatOnNetwork => _features['delete_chat'] == true;

  /// Whether this is a bridged group its network can't add someone to (a
  /// group text, for one, is a new group once someone is added). Bridges leave
  /// out what they don't support, as Google Messages does for SMS groups.
  bool get networkRefusesInvites {
    if (_features.isEmpty || isDirectChat) return false;
    final actions = _features['member_actions'];
    final level = actions is Map ? actions['invite'] : null;
    return level is! int || level < 1;
  }

  /// The people in a bridged chat: everyone but this account and the
  /// bridge's bot.
  List<User> get bridgedPeople => getParticipants()
      .where((u) => u.id != client.userID && !bridgeBotIds.contains(u.id))
      .toList();

  /// Whether the bridge refuses a caption on this kind of file (level < 1:
  /// rejected, dropped or unsupported).
  bool rejectsCaption(String msgType) {
    final file = _features['file'];
    final type = file is Map ? file[msgType] : null;
    final level = type is Map ? type['caption'] : null;
    return level is int && level < 1;
  }

  /// A map link to send as text for [geoUri] ("geo:lat,lon;u=5"), where the
  /// bridge can't carry a location (texts, Slack, ...); null where it can.
  String? locationLink(String? geoUri) {
    if (_features.isEmpty) return null; // not a bridged chat
    final level = _features['location_message'];
    if (level is int && level > 0) return null;
    final point = RegExp(
      r'^geo:(-?[\d.]+,-?[\d.]+)',
    ).firstMatch(geoUri ?? '')?[1];
    return point == null ? null : 'https://maps.google.com/?q=$point';
  }

  /// Sends the [content] of an existing message here (retry, forward, another
  /// network), its caption as a text of its own where the bridge refuses one.
  Future<void> sendCopy(Map<String, Object?> content) async {
    await postLoad();
    if (content['msgtype'] == MessageTypes.Location) {
      final link = locationLink(content.tryGet<String>('geo_uri'));
      if (link != null) {
        await sendTextEvent(link, parseCommands: false);
        return;
      }
    }
    final copy = Map<String, dynamic>.from(content);
    final caption = copy['body'], filename = copy['filename'];
    if (caption is! String ||
        filename is! String ||
        caption == filename ||
        !rejectsCaption('${copy['msgtype']}')) {
      await sendEvent(copy);
      return;
    }
    copy
      ..['body'] = filename
      ..remove('format')
      ..remove('formatted_body');
    await sendEvent(copy);
    await sendTextEvent(caption, parseCommands: false);
  }

  /// Whether this app blocked the chat (the bridge doesn't report it).
  bool get blockedHere =>
      roomAccountData[_blockedKey]?.content['blocked'] == true;

  Future<void> setBlockedOnNetwork(
    bool block, {
    bool reportSpam = false,
  }) async {
    await _sendBridgeAction(blockUserEventType, {
      'block': block,
      if (block && reportSpam) 'report_spam': true,
    });
    await client.setAccountDataPerRoom(client.userID!, id, _blockedKey, {
      'blocked': block,
    });
    // Also into LegacyChat's own Blocked list: hidden and muted.
    await setBlocked(block);
  }

  /// Deletes the conversation on the network (e.g. from Google Messages).
  Future<void> deleteChatOnNetwork() =>
      _sendBridgeAction(deleteChatEventType, const {});

  // Same as the SDK's private Room._sendContent: encrypted like a message,
  // but without a local echo in the timeline.
  Future<void> _sendBridgeAction(
    String type,
    Map<String, Object?> content,
  ) async {
    final payload = encrypted && client.encryptionEnabled
        ? await client.encryption!.encryptGroupMessagePayload(
            id,
            content,
            type: type,
          )
        : content;
    await client.sendMessage(
      id,
      payload.containsKey('ciphertext') ? EventTypes.Encrypted : type,
      client.generateUniqueTransactionId(),
      payload,
    );
  }
}

extension PhoneChatActions on Room {
  /// A chat bridged from Google Messages (mautrix-gmessages).
  bool get isGoogleMessagesChat =>
      [
        ...?states['m.bridge']?.values,
        ...?states['uk.half-shot.bridge']?.values,
      ].any(
        (e) =>
            e.content.tryGetMap<String, Object?>('protocol')?['id'] ==
            'gmessages',
      );

  /// Mirrors an action on the phone through our gmessages fork's
  /// /v3/lj/chat_action (mute | unmute | mark_unread | resend); Synapse
  /// doesn't pass mute or marked-unread to bridges.
  Future<void> phoneChatAction(String action, {String? eventId}) async {
    if (!isGoogleMessagesChat) return;
    await BridgeApi(client, 'gmessages').post('lj/chat_action', {
      'room_id': id,
      'action': action,
      'event_id': ?eventId,
    });
  }
}

/// Retries a message the bridge reported as not sent: Google Messages resends
/// its own copy from the phone; otherwise (or if the bridge never stored it)
/// the same content is sent again.
Future<void> retryBridgeSend(Event event) async {
  final room = event.room;
  if (room.isGoogleMessagesChat) {
    try {
      await room.phoneChatAction('resend', eventId: event.eventId);
      return;
    } on BridgeException catch (e) {
      if (e.status != 404) rethrow;
    }
  }
  await room.sendCopy(event.content);
}
