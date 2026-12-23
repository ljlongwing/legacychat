import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/signed_out_networks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('one notification per sign-out', () {
    Map<String, Object?> meta(String state) => {
      'meta': {'network': 'Facebook', 'state': state},
      'slack': {'network': 'Slack', 'state': 'CONNECTED'},
    };
    var c = signedOutChanges(meta('CONNECTED'), {});
    expect(c.fresh, isEmpty);
    // A blip isn't a sign-out.
    expect(signedOutChanges(meta('TRANSIENT_DISCONNECT'), {}).fresh, isEmpty);
    c = signedOutChanges(meta('BAD_CREDENTIALS'), {});
    expect(c.fresh, {'meta'});
    // Still signed out, or its bridge restarting: nothing new.
    for (final s in ['BAD_CREDENTIALS', 'UNREACHABLE', 'CONNECTING']) {
      c = signedOutChanges(meta(s), {'meta'});
      expect(c.fresh, isEmpty);
      expect(c.fixed, isEmpty, reason: s);
    }
    // Reconnected, or removed.
    expect(signedOutChanges(meta('CONNECTED'), {'meta'}).fixed, {'meta'});
    expect(signedOutChanges({}, {'meta'}).fixed, {'meta'});
  });

  test('read aloud pause ends by itself', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    expect(ReadAloud.pausedUntil, isNull);
    final soon = DateTime.now().add(const Duration(hours: 1));
    await ReadAloud.pauseUntil(soon);
    expect(ReadAloud.pausedLabel, startsWith('paused until '));
    await ReadAloud.pauseUntil(
      DateTime.now().subtract(const Duration(seconds: 1)),
    );
    expect(ReadAloud.pausedUntil, isNull);
    await ReadAloud.pauseUntil(soon);
    await ReadAloud.pauseUntil(null);
    expect(ReadAloud.pausedUntil, isNull);
  });
}
