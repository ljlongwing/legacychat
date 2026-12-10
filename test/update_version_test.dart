import 'package:fluffychat/utils/show_update_snackbar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('update banner only for strictly newer x.y.z', () {
    expect(isNewerVersion('2.12.0', '2.11.6'), isTrue);
    expect(isNewerVersion('v2.11.7', '2.11.6'), isTrue);
    expect(isNewerVersion('3.0.0', '2.11.6'), isTrue);
    expect(isNewerVersion('2.11.6', '2.11.6'), isFalse);
    expect(isNewerVersion('2.11.6-lj.1', '2.11.6'), isFalse);
    expect(isNewerVersion('2.10.9', '2.11.6'), isFalse);
    expect(isNewerVersion('nightly', '2.11.6'), isFalse);
  });
}
