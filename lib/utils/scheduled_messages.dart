import 'package:matrix/matrix.dart';

/// LJ fork: "Send later" via server-side delayed events (MSC4140). Synapse
/// holds the message and sends it at the chosen time, so it goes out even
/// when no client is running. A readable copy lives in room account data,
/// since an encrypted delayed event can't be read back for the list.
class ScheduledMessage {
  final String delayId;
  final String body;
  final DateTime at;
  const ScheduledMessage(this.delayId, this.body, this.at);

  Map<String, Object?> toJson() => {
    'delay_id': delayId,
    'body': body,
    'at': at.millisecondsSinceEpoch,
  };

  static ScheduledMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['delay_id'], body = json['body'], at = json['at'];
    if (id is! String || body is! String || at is! int) return null;
    return ScheduledMessage(id, body, DateTime.fromMillisecondsSinceEpoch(at));
  }
}

extension ScheduledMessages on Room {
  static const accountDataType = 'tech.mylegacy.scheduled';
  static const _api = '/client/unstable/org.matrix.msc4140/delayed_events';

  /// Pending scheduled messages, soonest first (sent ones drop off by time).
  List<ScheduledMessage> get scheduledMessages {
    final items = roomAccountData[accountDataType]?.content['items'];
    if (items is! List) return [];
    final now = DateTime.now();
    return items
        .map(ScheduledMessage.fromJson)
        .whereType<ScheduledMessage>()
        .where((m) => m.at.isAfter(now))
        .toList()
      ..sort((a, b) => a.at.compareTo(b.at));
  }

  /// The readable copies are plaintext on the server: drop the ones already
  /// sent instead of leaving them there until the next schedule/cancel.
  Future<void> pruneSentScheduled() async {
    final items = roomAccountData[accountDataType]?.content['items'];
    if (items is! List || items.length == scheduledMessages.length) return;
    await _saveScheduled(scheduledMessages);
  }

  Future<void> _saveScheduled(List<ScheduledMessage> items) =>
      client.setAccountDataPerRoom(client.userID!, id, accountDataType, {
        'items': items.map((m) => m.toJson()).toList(),
      });

  Future<void> scheduleText(String body, DateTime at) async {
    final delay = at.difference(DateTime.now()).inMilliseconds;
    if (delay < 1000) throw Exception('Pick a time in the future');
    var content = <String, Object?>{'msgtype': MessageTypes.Text, 'body': body};
    var type = EventTypes.Message;
    if (encrypted && client.encryptionEnabled) {
      content = await client.encryption!.encryptGroupMessagePayload(
        id,
        content,
        type: type,
      );
      type = EventTypes.Encrypted;
    }
    final txn = client.generateUniqueTransactionId();
    final res = await client.request(
      RequestType.PUT,
      '/client/v3/rooms/${Uri.encodeComponent(id)}/send/$type/$txn',
      query: {'org.matrix.msc4140.delay': '$delay'},
      data: content,
    );
    final delayId = res['delay_id'];
    if (delayId is! String) {
      throw Exception('Server did not accept the scheduled message');
    }
    await _saveScheduled([
      ...scheduledMessages,
      ScheduledMessage(delayId, body, at),
    ]);
  }

  Future<void> cancelScheduled(ScheduledMessage message) async {
    try {
      await client.request(
        RequestType.POST,
        '$_api/${Uri.encodeComponent(message.delayId)}',
        data: {'action': 'cancel'},
      );
    } on MatrixException catch (e) {
      // Already sent or gone: just drop it from the list.
      if (e.response?.statusCode != 404) rethrow;
    }
    await _saveScheduled(
      scheduledMessages.where((m) => m.delayId != message.delayId).toList(),
    );
  }
}
