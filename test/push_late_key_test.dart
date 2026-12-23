import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('a push waits for a message key that arrives late', () async {
    final client = await prepareTestClient();
    final room = Room(id: const RoomId('!a:example.org'), client: client);
    Event make(String type, Map<String, Object?> content) => Event(
      type: type,
      content: content,
      eventId: const EventId(r'$1'),
      senderId: const UserId('@b:example.org'),
      originServerTs: DateTime(2026, 12, 22),
      room: room,
    );
    final locked = make(EventTypes.Encrypted, {
      'msgtype': MessageTypes.BadEncrypted,
      'session_id': 's',
      'can_request_session': true,
    });
    final open = make(EventTypes.Message, {'msgtype': 'm.text', 'body': 'hi'});

    var tries = 0;
    final late = await decryptOnceKeyArrives(
      locked,
      (e) async => ++tries < 3 ? e : open,
      gap: Duration.zero,
    );
    expect((late.body, tries), ('hi', 3));

    // Never arrives: gives up. Already readable: no wait.
    tries = 0;
    Future<Event> never(Event e) async {
      tries++;
      return e;
    }

    await decryptOnceKeyArrives(locked, never, gap: Duration.zero);
    expect(tries, 16);
    await decryptOnceKeyArrives(open, never, gap: Duration.zero);
    expect(tries, 16);
  });
}
