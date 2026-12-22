import 'package:fluffychat/utils/failed_sends.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('failed send stays until a newer message goes out', () {
    // My message 1 fails.
    var (e, isNew) = FailedSends.update(null, r'$1', 100, failed: true);
    expect(isNew, isTrue);
    expect(e['e'], r'$1');
    // The bridge's notice for the same message: no second notification.
    (e, isNew) = FailedSends.update(e, r'$1', 100, failed: true);
    expect(isNew, isFalse);
    // Someone else's reply changes nothing (not handled here), and seeing
    // message 1 itself again doesn't clear it.
    (e, _) = FailedSends.update(e, r'$1', 100, failed: false);
    expect(e['e'], r'$1');
    // A newer message of mine goes out: cleared.
    (e, _) = FailedSends.update(e, r'$2', 200, failed: false);
    expect(e['e'], isNull);
    // An older message failing afterwards doesn't count.
    (e, isNew) = FailedSends.update(e, r'$0', 50, failed: true);
    expect(isNew, isFalse);
    expect(e['e'], isNull);
  });

  test('the network delivering it after all clears it', () {
    var (e, _) = FailedSends.update(null, r'$1', 100, failed: false);
    (e, _) = FailedSends.update(e, r'$1', 100, failed: true);
    expect(e['e'], r'$1', reason: 'my own echo arrives before the failure');
    (e, _) = FailedSends.update(
      e,
      r'$1',
      100,
      failed: false,
      confirmsEvent: true,
    );
    expect(e['e'], isNull);
  });
}
