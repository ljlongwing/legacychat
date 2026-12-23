import 'package:matrix/matrix.dart';

/// Bridges (mautrix, message_status_events: true) report per message whether
/// it reached the network, as an unencrypted event related to the message.
const bridgeSendStatusType = 'com.beeper.message_send_status';

enum BridgeSendState { sent, delivered, failed }

class BridgeSendStatus {
  final BridgeSendState state;
  final String? message; // human-readable failure reason

  /// The phone took the text but never said whether it went out, so it still
  /// may (our texts bridge, mautrix-phonesms).
  final bool noAnswer;
  const BridgeSendStatus(this.state, [this.message, this.noAnswer = false]);

  /// From one status event's content; null for PENDING/unknown.
  static BridgeSendStatus? fromContent(Map<String, Object?> content) {
    switch (content['status']) {
      case 'SUCCESS':
        final delivered = content['delivered_to_users'];
        return BridgeSendStatus(
          delivered is List && delivered.isNotEmpty
              ? BridgeSendState.delivered
              : BridgeSendState.sent,
        );
      case 'FAIL_RETRIABLE':
      case 'FAIL_PERMANENT':
        return BridgeSendStatus(
          BridgeSendState.failed,
          content['message'] as String?,
          content['reason'] == 'io.github.ljlongwing.phone_no_answer',
        );
    }
    return null;
  }
}

/// Whether the phone behind this texts chat has stopped sending: the newest
/// result in [events] (newest first) is a text it never answered for.
bool phoneNotSending(List<Event> events, DateTime now) {
  for (final e in events) {
    if (e.type != bridgeSendStatusType) continue;
    final status = BridgeSendStatus.fromContent(e.content);
    if (status == null) continue;
    return status.noAnswer &&
        now.difference(e.originServerTs) < const Duration(hours: 1);
  }
  return false;
}

/// The chat's last event says a message of mine failed: not sent from this
/// device, or the bridge's "not bridged" warning (it is the preview until the
/// network reports success, see the client's last-event handling).
bool isFailedSendPreview(Event? last, String? ownUserId) =>
    last != null &&
    ((last.senderId == ownUserId && last.status.isError) ||
        (last.messageType == MessageTypes.Notice &&
            last.body.contains('Your message was not bridged')));

extension BridgeSendStatusEvent on Event {
  /// Latest bridge status for this (own) message, or null if none arrived.
  BridgeSendStatus? bridgeSendStatus(Timeline timeline) {
    final statuses =
        aggregatedEvents(
            timeline,
            RelationshipTypes.reference,
          ).where((e) => e.type == bridgeSendStatusType).toList()
          ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
    for (final e in statuses.reversed) {
      final s = BridgeSendStatus.fromContent(e.content);
      if (s != null) return s;
    }
    return null;
  }
}

/// Everyone else (not bridge bots) with a read receipt in this timeline:
/// display name -> time of the newest message they've read up to.
Map<String, DateTime> othersReadTimes(Timeline timeline) {
  final me = timeline.room.client.userID;
  final read = <String, DateTime>{};
  for (final event in timeline.events) {
    for (final r in event.receipts) {
      if (r.user.id == me || _bridgeBot.hasMatch(r.user.id)) continue;
      read.putIfAbsent(r.user.calcDisplayname(), () => event.originServerTs);
    }
  }
  return read;
}

/// Names of those who have read a message sent at [sent].
List<String> readersOf(Map<String, DateTime> readTimes, DateTime sent) => [
  for (final MapEntry(:key, :value) in readTimes.entries)
    if (!sent.isAfter(value)) key,
];

final _bridgeBot = RegExp(r'^@[a-z0-9_]*bot:');
