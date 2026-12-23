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
}
