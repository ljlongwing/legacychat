import 'package:fluffychat/pages/settings_notifications/push_rule_extensions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

void main() {
  test('switch reads "on = notify" for silencing and notifying rules', () {
    final quiet = PushRule(
      ruleId: '.m.rule.suppress_notices',
      default$: true,
      enabled: true,
      actions: [],
    );
    final loud = PushRule(
      ruleId: '.m.rule.message',
      default$: true,
      enabled: true,
      actions: ['notify'],
    );
    expect(quiet.isQuiet, isTrue);
    expect(quiet.notifySwitchValue, isFalse); // bots currently silenced
    expect(loud.notifySwitchValue, isTrue);
  });
}
