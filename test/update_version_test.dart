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
    // LegacyChat CalVer (YYYY.M.N)
    expect(isNewerVersion('v2026.12.1', '2026.12.0'), isTrue);
    expect(isNewerVersion('2027.1.0', '2026.12.9'), isTrue);
    expect(isNewerVersion('2026.12.0', '2.11.6'), isTrue);
  });

  test('release asset matching (versioned Windows installer)', () {
    const setup = 'LegacyChat-Setup-*.exe';
    expect(
      UpdateNotifier.assetMatches('LegacyChat-Setup-2026.12.2.exe', setup),
      isTrue,
    );
    expect(
      UpdateNotifier.assetMatches('LegacyChat-windows-x64.zip', setup),
      isFalse,
    );
    expect(UpdateNotifier.assetMatches('LegacyChat-Setup-.ex', setup), isFalse);
    expect(UpdateNotifier.assetMatches(null, setup), isFalse);
    const apk = 'LegacyChat-android-arm64.apk';
    expect(UpdateNotifier.assetMatches(apk, apk), isTrue);
    expect(UpdateNotifier.assetMatches('x$apk', apk), isFalse);
  });
}
