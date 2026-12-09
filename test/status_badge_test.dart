import 'package:fluffychat/widgets/status_badge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bridge problems from published states', () {
    expect(bridgeProblems(null), isEmpty);
    expect(
      bridgeProblems({
        'slack': {'network': 'Slack', 'state': 'CONNECTED'},
        'gmessages': {'network': 'Google Messages', 'state': 'BAD_CREDENTIALS'},
        'meta': {'network': 'Facebook Messenger', 'state': 'UNREACHABLE'},
      }),
      ['Google Messages: BAD_CREDENTIALS', 'Facebook Messenger: UNREACHABLE'],
    );
  });
}
