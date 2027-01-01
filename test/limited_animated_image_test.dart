import 'package:fluffychat/widgets/limited_animated_image.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an animation freezes at the end of a loop, not in the middle', () {
    const stop = LimitedAnimatedImage.shouldStop;
    const early = Duration(seconds: 9);
    const late = Duration(seconds: 11);
    expect(stop(20, 20, early), isFalse); // loop done, time left
    expect(stop(25, 20, late), isFalse); // time up, mid-loop
    expect(stop(40, 20, late), isTrue);
    expect(stop(1, 1, Duration.zero), isTrue); // still image
  });
}
