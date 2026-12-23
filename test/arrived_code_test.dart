import 'package:fluffychat/utils/verification_code.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('offers only a code someone else just sent', () async {
    final client = await prepareTestClient(loggedIn: true);
    final room = Room(id: const RoomId('!a:example.org'), client: client);
    String? offered(
      String body, {
      UserId? from,
      Duration age = Duration.zero,
    }) => VerificationCode.justArrived(
      Event(
        type: EventTypes.Message,
        content: {'msgtype': 'm.text', 'body': body},
        eventId: const EventId(r'$1'),
        senderId: from ?? const UserId('@b:example.org'),
        originServerTs: DateTime.now().subtract(age),
        room: room,
      ),
    );

    const text = '482913 is your Facebook confirmation code';
    expect(offered(text), '482913');
    expect(offered('see you at 1230'), isNull);
    expect(offered(text, age: const Duration(hours: 1)), isNull);
    expect(client.userID, isNotNull);
    expect(offered(text, from: client.userID), isNull);
  });
}
