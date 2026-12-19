// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:fluffychat/utils/hidden_messages.dart';
import 'package:fluffychat/utils/ios_tapback.dart';
import 'package:matrix/matrix.dart';

extension VisibleInGuiExtension on List<Event> {
  List<Event> filterByVisibleInGui({
    String? exceptionEventId,
    String? threadId,
  }) {
    // LJ fork: iPhone tapbacks matched to a message show as reactions there.
    final tapbacks = tapbackIndex(this).hidden;
    final hiddenForMe = isEmpty ? const <String>{} : first.room.hiddenForMe;
    // LJ fork: a bridge's "not bridged" warning goes away once the same
    // message later reports SUCCESS (networks like Google Messages retry).
    final latestStatus = <String, Object?>{};
    for (final e in this) {
      if (e.type != bridgeSendStatusType) continue;
      final target = e.relationshipEventId;
      // Newest first, so the first status seen per message is its latest.
      if (target != null) {
        latestStatus.putIfAbsent(target, () => e.content['status']);
      }
    }
    return where((event) {
      if (latestStatus.isNotEmpty &&
          _isRecoveredBridgeError(event, latestStatus)) {
        return false;
      }
      if (tapbacks.contains(event.eventId)) return false;
      if (hiddenForMe.contains(event.eventId)) return false;
      if (threadId != null &&
          event.relationshipType != RelationshipTypes.reaction) {
        if ((event.relationshipType != RelationshipTypes.thread ||
                event.relationshipEventId != threadId) &&
            event.eventId != threadId) {
          return false;
        }
      } else if (event.relationshipType == RelationshipTypes.thread) {
        return false;
      }
      return event.isVisibleInGui || event.eventId == exceptionEventId;
    }).toList();
  }
}

bool _isRecoveredBridgeError(Event event, Map<String, Object?> latestStatus) {
  if (event.messageType != MessageTypes.Notice ||
      !event.body.contains('Your message was not bridged')) {
    return false;
  }
  final target = event.content
      .tryGetMap<String, Object?>('m.relates_to')
      ?.tryGetMap<String, Object?>('m.in_reply_to')
      ?.tryGet<String>('event_id');
  return target != null && latestStatus[target] == 'SUCCESS';
}

extension IsStateExtension on Event {
  bool get isVisibleInGui =>
      // always filter out edit and reaction relationships
      !{
        RelationshipTypes.edit,
        RelationshipTypes.reaction,
      }.contains(relationshipType) &&
      // always filter out m.key.* and other known but unimportant events
      !isKnownHiddenStates &&
      // event types to hide: redaction and reaction events
      // if a reaction has been redacted we also want it to be hidden in the timeline
      // (LJ fork: plus bridge send-status receipts, shown as ticks instead)
      !{
        EventTypes.Reaction,
        EventTypes.Redaction,
        bridgeSendStatusType,
        ...bridgeActionEventTypes,
      }.contains(type) &&
      // if we enabled to hide all redacted events, don't show those
      (!AppSettings.hideRedactedEvents.value || !redacted) &&
      // if we enabled to hide all unknown events, don't show those
      (!AppSettings.hideUnknownEvents.value || isEventTypeKnown);

  bool get isState => !{EventTypes.Message, EventTypes.Sticker}.contains(type);

  bool get isCollapsedState => !{
    EventTypes.Message,
    EventTypes.Sticker,
    EventTypes.RoomCreate,
    EventTypes.RoomTombstone,
  }.contains(type);

  bool get isKnownHiddenStates =>
      {PollEventContent.responseType}.contains(type) ||
      type.startsWith('m.key.verification.');
}
