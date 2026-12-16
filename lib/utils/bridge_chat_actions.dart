// LJ fork: chat actions a mautrix bridge offers (block, block & report spam,
// delete the chat on the network). The bridge says which ones a chat
// supports in its com.beeper.room_features state; the action itself is an
// event sent to the chat, which the bridge carries out on the network.

import 'package:matrix/matrix.dart';

const blockUserEventType = 'com.beeper.block_user';
const deleteChatEventType = 'com.beeper.delete_chat';

/// Event types the bridge consumes; never shown in the timeline.
const bridgeActionEventTypes = {blockUserEventType, deleteChatEventType};

const _blockedKey = 'tech.mylegacy.blocked';

extension BridgeChatActions on Room {
  Map<String, Object?> get _features =>
      getState('com.beeper.room_features')?.content ?? const {};

  bool get canBlockUser => _features['block_user'] == true;
  bool get canReportSpam => _features['report_spam'] == true;
  bool get canDeleteChatOnNetwork => _features['delete_chat'] == true;

  /// Whether this app blocked the chat (the bridge doesn't report it).
  bool get blockedHere =>
      roomAccountData[_blockedKey]?.content['blocked'] == true;

  Future<void> setBlocked(bool block, {bool reportSpam = false}) async {
    await _sendBridgeAction(blockUserEventType, {
      'block': block,
      if (block && reportSpam) 'report_spam': true,
    });
    await client.setAccountDataPerRoom(client.userID!, id, _blockedKey, {
      'blocked': block,
    });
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
