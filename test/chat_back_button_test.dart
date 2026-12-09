import 'package:fluffychat/widgets/chat_back_button.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('bridge state notices', () {
    Map<String, Object?> n(String s) => {
      'msgtype': 'm.text',
      'fi.mau.bridge_state': {'state_event': s},
    };
    expect(isBridgeErrorContent(n('BAD_CREDENTIALS')), isTrue);
    expect(isBridgeErrorContent(n('TRANSIENT_DISCONNECT')), isTrue);
    expect(isBridgeErrorContent(n('UNKNOWN_ERROR')), isTrue);
    expect(isBridgeErrorContent(n('CONNECTED')), isFalse);
    expect(isBridgeErrorContent({'body': 'hi'}), isFalse);
  });
}
