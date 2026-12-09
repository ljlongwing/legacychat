import 'package:matrix/matrix.dart';

/// Bridges (mautrix, message_status_events: true) report per message whether
/// it reached the network, as an unencrypted event related to the message.
const bridgeSendStatusType = 'com.beeper.message_send_status';

enum BridgeSendState { sent, delivered, failed }

class BridgeSendStatus {
  final BridgeSendState state;
  final String? message; // human-readable failure reason
  const BridgeSendStatus(this.state, [this.message]);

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
        );
    }
    return null;
  }
}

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

/// Newest message time that someone else (not a bridge bot) has read up to,
/// from their read receipts; null if none in this timeline.
DateTime? othersReadUpTo(Timeline timeline) {
  final me = timeline.room.client.userID;
  for (final event in timeline.events) {
    final readers = event.receipts.where(
      (r) => r.user.id != me && !_bridgeBot.hasMatch(r.user.id),
    );
    if (readers.isNotEmpty) return event.originServerTs;
  }
  return null;
}

final _bridgeBot = RegExp(r'^@[a-z0-9_]*bot:');
