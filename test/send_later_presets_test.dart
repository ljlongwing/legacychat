import 'package:fluffychat/pages/chat/send_later_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('send later presets', () {
    // Tue 2026-12-08 10:54
    final now = DateTime(2026, 12, 8, 10, 54);
    final p = {for (final (l, at) in sendLaterPresets(now)) l: at};
    expect(p['in an hour'], DateTime(2026, 12, 8, 11, 54));
    expect(p['this evening'], DateTime(2026, 12, 8, 20));
    expect(p['this weekend'], DateTime(2026, 12, 12, 9));
    expect(p['next monday'], DateTime(2026, 12, 14, 9));
    expect(p['next month'], DateTime(2027, 1, 8, 10, 54));
    // Saturday 21:00: no "this evening", weekend = next Saturday.
    final sat = {
      for (final (l, at) in sendLaterPresets(DateTime(2026, 12, 12, 21))) l: at,
    };
    expect(sat.containsKey('this evening'), isFalse);
    expect(sat['this weekend'], DateTime(2026, 12, 19, 9));
    expect(
      sat.values.every((at) => at.isAfter(DateTime(2026, 12, 12, 21))),
      isTrue,
    );
    // Across the fall-back DST change (US, 2026-11-01): still the right day.
    final dst = {
      for (final (l, at) in sendLaterPresets(DateTime(2026, 10, 29, 10))) l: at,
    };
    expect(dst['next monday'], DateTime(2026, 11, 2, 9));
    final nov1 = {
      for (final (l, at) in sendLaterPresets(DateTime(2026, 11, 1, 10))) l: at,
    };
    expect(nov1['tomorrow morning'], DateTime(2026, 11, 2, 9));
  });
}
