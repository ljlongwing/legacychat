import 'package:fluffychat/utils/bridge_send_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('status event content maps to sent / delivered / failed', () {
    expect(
      BridgeSendStatus.fromContent({'status': 'SUCCESS'})!.state,
      BridgeSendState.sent,
    );
    expect(
      BridgeSendStatus.fromContent({
        'status': 'SUCCESS',
        'delivered_to_users': [],
      })!.state,
      BridgeSendState.sent,
    );
    expect(
      BridgeSendStatus.fromContent({
        'status': 'SUCCESS',
        'delivered_to_users': ['@gmessages_1.5:x'],
      })!.state,
      BridgeSendState.delivered,
    );
    final fail = BridgeSendStatus.fromContent({
      'status': 'FAIL_PERMANENT',
      'message': 'No signal',
    })!;
    expect(fail.state, BridgeSendState.failed);
    expect(fail.message, 'No signal');
    expect(BridgeSendStatus.fromContent({'status': 'PENDING'}), isNull);
  });

  test('readersOf: everyone whose read point is at or after the message', () {
    final t = DateTime(2026, 12, 9, 12);
    final times = {'Ang': t, 'Jason': t.subtract(const Duration(minutes: 5))};
    expect(readersOf(times, t), ['Ang']);
    expect(readersOf(times, t.subtract(const Duration(hours: 1))), [
      'Ang',
      'Jason',
    ]);
    expect(readersOf(times, t.add(const Duration(seconds: 1))), isEmpty);
  });
}
