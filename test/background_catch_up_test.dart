import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/notifications/background_catch_up.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'utils/test_client.dart';

void main() {
  test('a push brings the chat list up to date, only off screen', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final client = await prepareTestClient();
    await client.abortSync(); // stands for the loop Android killed
    var synced = 0;
    client.onSync.stream.listen((_) => synced++);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await catchUpInBackground([client]);
    expect(synced, 0, reason: 'on screen: the normal sync runs');

    // Detached keeps the loop off afterwards, so the count is ours alone.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await AppSettings.syncInBackground.setItem(false);
    await catchUpInBackground([client]);
    expect(synced, 0, reason: 'turned off');

    await AppSettings.syncInBackground.setItem(true);
    // A burst of three: the first, and one more round for the rest.
    final first = catchUpInBackground([client]);
    await Future.wait([
      first,
      catchUpInBackground([client]),
      catchUpInBackground([client]),
    ]);
    expect(synced, 2);
    expect(client.syncPending, isFalse);
  });
}
