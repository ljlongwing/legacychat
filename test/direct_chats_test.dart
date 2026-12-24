import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  test('direct chats follow account data updates', () async {
    final client = await prepareTestClient();
    await client.abortSync();
    void set(Map<String, Object?> content) => client.accountData['m.direct'] =
        BasicEvent(type: 'm.direct', content: content);
    Room room(String id) => Room(id: RoomId(id), client: client);
    final a = room('!a:example.org');
    final b = room('!b:example.org');

    set({
      '@ann:example.org': ['!a:example.org'],
      '@bob:example.org': ['!a:example.org'],
      '@broken:example.org': 'not a list',
    });
    expect(a.directChatMatrixID, '@ann:example.org');
    expect(b.isDirectChat, isFalse);

    // Moved to someone else, and a chat that wasn't one becomes one.
    set({
      '@bob:example.org': ['!a:example.org', '!b:example.org'],
    });
    expect(a.directChatMatrixID, '@bob:example.org');
    expect(b.directChatMatrixID, '@bob:example.org');

    client.accountData.remove('m.direct');
    expect(a.isDirectChat, isFalse);
    expect(client.directChats, isEmpty);
  });
}
