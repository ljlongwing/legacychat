import 'dart:isolate';
import 'dart:ui';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'utils/test_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('io.github.ljlongwing.legacychat/speak');

  test('Stop reading silences everything; a read chat only itself', () async {
    // Nothing on the other end (not Android): no error.
    await ReadAloud.stop();

    final calls = <(String, Object?)>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) async {
          calls.add((c.method, c.arguments));
          return null;
        });

    await notificationTap(
      const NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: stopReadingAction,
      ),
      clients: [],
    );
    expect(calls.single, ('stop', null));

    calls.clear();
    await ReadAloud.stop(['!a:example.org']);
    expect(calls.single.$1, 'stop');
    expect(calls.single.$2, ['!a:example.org']);

    // Dismissed, e.g. on a watch.
    final client = await prepareTestClient();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (c) async => c.method == 'getActiveNotifications' ? <Object>[] : null,
        );
    calls.clear();
    await notificationTap(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.notificationDismissed,
        payload: FluffyChatPushPayload(
          client.clientName,
          '!a:example.org',
          r'$1',
        ).toString(),
      ),
      clients: [client],
    );
    expect(calls.single.$1, 'stop');
    expect(calls.single.$2, ['!a:example.org']);
  });

  test('a dismissal is passed on to the running app', () async {
    const dismissed = NotificationResponse(
      notificationResponseType: NotificationResponseType.notificationDismissed,
      id: 7,
      payload: 'x',
    );
    // App not running: nothing to stop, and it isn't started for this.
    await notificationTapBackground(dismissed);

    final port = ReceivePort();
    IsolateNameServer.registerPortWithName(
      port.sendPort,
      AppConfig.mainIsolatePortName,
    );
    addTearDown(
      () => IsolateNameServer.removePortNameMapping(
        AppConfig.mainIsolatePortName,
      ),
    );
    await notificationTapBackground(dismissed);
    final got = NotificationResponseJson.fromJsonString(
      await port.first as String,
    );
    expect(
      got.notificationResponseType,
      NotificationResponseType.notificationDismissed,
    );
    expect((got.id, got.payload), (7, 'x'));
  });
}
