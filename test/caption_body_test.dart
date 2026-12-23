import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('a picture with a caption reads as the caption', () async {
    final client = await prepareTestClient();
    final room = Room(id: const RoomId('!a:example.org'), client: client);
    String read(Map<String, Object?> content) =>
        Event(
          type: EventTypes.Message,
          content: {'msgtype': MessageTypes.Image, ...content},
          eventId: const EventId(r'$1'),
          senderId: const UserId('@ha:example.org'),
          originServerTs: DateTime(2026, 12, 22),
          room: room,
        ).calcLocalizedBody(
          const MatrixDefaultLocalizations(),
          plaintextBody: true,
          hideReply: true,
          hideEdit: true,
          removeMarkdown: true,
        );

    expect(
      read({'body': 'Person at Front door', 'filename': 'image.jpg'}),
      '🖼️ Person at Front door',
    );
    // No caption: still says it's a picture, even when markdown would
    // change the file name.
    for (final name in ['image.jpg', '_my_pic_.jpg']) {
      expect(
        read({'body': name, 'filename': name}),
        contains('sent a picture'),
      );
      expect(read({'body': name}), contains('sent a picture'));
    }
  });
}
