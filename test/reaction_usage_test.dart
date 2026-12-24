import 'package:fluffychat/utils/reaction_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('offers the five most used, without stickers or repeats', () async {
    final client = await prepareTestClient();
    void counts(Map<String, int> c) =>
        client.accountData[ReactionUsage.accountDataType] = BasicEvent(
          type: ReactionUsage.accountDataType,
          content: {'counts': c},
        );

    counts({'💜': 2, '😂': 9, 'mxc://a/b': 50});
    expect(ReactionUsage.top(client), ['😂', '💜', '👍', '❤️', '😮']);

    counts({'a': 1, 'b': 2, 'c': 3, 'd': 4, 'e': 5, 'f': 6});
    expect(ReactionUsage.top(client), ['f', 'e', 'd', 'c', 'b']);
  });

  test(
    'a reaction removed while still being sent is removed for good',
    () async {
      final client = await prepareTestClient();
      await client.abortSync();
      final roomId = RoomId('!1234:fakeServer.notExisting');
      await client.handleSync(
        SyncUpdate(
          nextBatch: '',
          rooms: RoomsUpdate(join: {roomId: JoinedRoomUpdate()}),
        ),
      );
      final room = client.getRoomById(roomId)!;
      final timeline = await room.getTimeline();
      Iterable<Event> mine() => timeline.events.where(
        (e) => e.type == EventTypes.Reaction && e.senderId == client.userID,
      );
      Iterable<String> redactions() => FakeMatrixApi.calledEndpoints.keys.where(
        (e) => e.contains('/redact/'),
      );

      final sending = room.sendCountedReaction(r'$target', '👍');
      while (mine().isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      final early = mine().single;
      expect(early.status.isSending, isTrue);

      await Future.wait([early.removeReaction(), early.removeReaction()]);
      final id = await sending;
      expect(redactions(), hasLength(1));
      expect(redactions().single, contains(Uri.encodeComponent(id!)));

      // A tap on the confirmed one, before the removal is back: not sent twice.
      await mine().single.removeReaction();
      expect(redactions(), hasLength(1));
    },
  );
}
