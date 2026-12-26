import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/widgets/app_lock.dart';
import 'package:fluffychat/widgets/pattern_pad.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

class _Notifications implements FlutterLocalNotificationsPlugin {
  final shown = <Map<Symbol, dynamic>>[];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #show) shown.add(call.namedArguments);
    return Future<void>.value();
  }
}

/// Drags over [dots] (1 to 9) without lifting.
Future<void> draw(WidgetTester tester, String dots) async {
  final corner = tester.getTopLeft(find.byType(PatternPad));
  final cell = tester.getSize(find.byType(PatternPad)).width / 3;
  Offset at(String dot) {
    final i = int.parse(dot) - 1;
    return corner + Offset((i % 3 + 0.5) * cell, (i ~/ 3 + 0.5) * cell);
  }

  final finger = await tester.startGesture(at(dots[0]));
  for (final dot in dots.substring(1).split('')) {
    await finger.moveTo(at(dot));
  }
  await finger.up();
  await tester.pump();
}

void main() {
  test('with the lock on, a notification shows no name or text', () async {
    final client = await prepareTestClient(loggedIn: true);
    await client.abortSync();
    final roomId = RoomId('!lock:fakeServer.notExisting');
    await client.handleSync(
      SyncUpdate(
        nextBatch: '',
        rooms: RoomsUpdate(join: {roomId: JoinedRoomUpdate()}),
      ),
    );
    final l10n = await lookupL10n(const Locale('en'));
    Future<Map<Symbol, dynamic>> push() async {
      final plugin = _Notifications();
      await pushHelper(
        PushNotification.fromJson({
          'room_id': roomId,
          'event_id': r'$secret',
          'type': 'm.room.message',
          'sender': '@pat:fakeServer.notExisting',
          'content': {'msgtype': 'm.text', 'body': 'the secret text'},
          'devices': <Object?>[],
        }),
        clients: [client],
        l10n: l10n,
        flutterLocalNotificationsPlugin: plugin,
      );
      return plugin.shown.single;
    }

    expect((await push())[#body], contains('the secret text'));

    await AppSettings.appLockOn.setItem(true);
    addTearDown(() => AppSettings.appLockOn.setItem(false));
    final locked = await push();
    expect(locked[#title], l10n.newMessageInFluffyChat);
    expect(locked[#body], l10n.openAppToReadMessages);
    final android =
        (locked[#notificationDetails] as NotificationDetails).android!;
    expect(android.shortcutId, isNull);
    expect(android.actions, isNull);
    expect(android.styleInformation, isNot(isA<MessagingStyleInformation>()));
    // Tapping it still opens the chat.
    expect(locked[#payload], contains(roomId));
  });

  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: child,
  );

  testWidgets('the right pattern unlocks, a wrong one makes you wait', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const AppLockWidget(
          pincode: 'p14789',
          useBiometrics: false,
          isLoggedIn: true,
          child: Text('chats'),
        ),
      ),
    );
    await tester.pumpAndSettle(); // the texts load
    final lock = tester.state<AppLock>(find.byType(AppLockWidget));
    expect(lock.isLocked, isTrue);

    await draw(tester, '1236');
    expect(find.textContaining('Wrong pattern'), findsOneWidget);
    await draw(tester, '14789');
    expect(lock.isLocked, isTrue, reason: 'still waiting');

    await tester.pump(const Duration(seconds: 6));
    await draw(tester, '14789');
    expect(lock.isLocked, isFalse);
  });

  testWidgets('a new pattern is drawn twice; skipped dots count', (
    tester,
  ) async {
    String? chosen;
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => chosen = await showNewPatternDialog(context),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle(); // the texts load
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await draw(tester, '123');
    expect(find.textContaining('Too short'), findsOneWidget);
    // 1 to 3 passes over 2, and 3 to 9 over 6.
    await draw(tester, '139');
    expect(find.textContaining('once more'), findsOneWidget);
    await draw(tester, '1478');
    expect(find.textContaining("didn't match"), findsOneWidget);
    await draw(tester, '139');
    await draw(tester, '12369');
    await tester.pumpAndSettle();
    expect(chosen, '12369');
  });

  test('only a PIN or pattern of four or more turns the lock on', () {
    expect(['123456', '1234', 'p1478'].every(AppLock.isUsable), isTrue);
    expect([null, '', '123', 'p147', 'abcd'].any(AppLock.isUsable), isFalse);
  });
}
