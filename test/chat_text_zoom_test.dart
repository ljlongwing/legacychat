import 'package:fluffychat/pages/chat/chat_text_zoom.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pinch factor is clamped to the Settings slider range and steps', () {
    expect(ChatTextZoom.clampFactor(1.0), 1.0);
    expect(ChatTextZoom.clampFactor(1.234), 1.2);
    expect(ChatTextZoom.clampFactor(1.26), 1.3);
    expect(ChatTextZoom.clampFactor(0.1), 0.5);
    expect(ChatTextZoom.clampFactor(9), 2.5);
  });
}
