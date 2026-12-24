// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/widgets/chat_actions.dart';
import 'package:fluffychat/widgets/chat_settings_popup_menu.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

/// The chat list's long-press menu and the ⋮ menu in a chat lead to the same
/// submenus, and both stay short.
void main() {
  late Client client;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
    client.backgroundSync = false;
  });

  testWidgets('both menus open the shared submenus', (tester) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final room = client.rooms.firstWhere(
      (r) => r.membership == Membership.join && !r.isSpace,
    );
    await tester.pumpWidget(
      FluffyChatApp(
        clients: [client],
        store: await SharedPreferences.getInstance(),
        appLockSettings: (pincode: null, useBiometrics: false),
        locale: const Locale('en'),
        // The menu leaves the chat through the router, so give it one.
        testWidget: InheritedGoRouter(
          goRouter: FluffyChatApp.router,
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(actions: [ChatSettingsPopupMenu(room, true)]),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    await tester.runAsync(room.postLoad); // as opening the chat does

    final context = tester.element(find.byType(ChatSettingsPopupMenu));
    Set<ChatContextAction> values(List<PopupMenuEntry<ChatContextAction>> l) =>
        {for (final e in l) (e as PopupMenuItem<ChatContextAction>).value!};
    final list = values(chatListMenuItems(context, room));
    final shared = values(sharedChatMenuItems(context, room));
    expect(list.length, lessThanOrEqualTo(9));
    expect(list, containsAll(shared));
    expect(shared, {
      if (room.isDirectChat) ChatContextAction.editMerged,
      ChatContextAction.notificationsMenu,
      ChatContextAction.remindMenu,
      ChatContextAction.organizeMenu,
      ChatContextAction.removeMenu,
    });

    // The same Block choices show inside the chat list's folders.
    List<ChatContextAction> block() => [
      for (final (action, _, _) in blockChoices(context, room)) action,
    ];
    expect(block(), [ChatContextAction.blockChat]);
    // ignore: invalid_use_of_internal_member
    room.setState(
      StrippedStateEvent(
        type: 'com.beeper.room_features',
        content: {'block_user': true, 'report_spam': true},
        senderId: UserId('@bridgebot:example.org'),
        stateKey: 'bridge',
      ),
    );
    expect(block(), [
      ChatContextAction.networkBlock,
      ChatContextAction.networkBlockReport,
    ]);

    for (final (menu, item) in [
      ('Notifications', 'Mute chat'),
      ('Remind or snooze', 'Snooze…'),
      ('Organize', 'Add tag'),
      ('Block or leave', 'Leave'),
    ]) {
      await tester.tap(find.byType(ChatSettingsPopupMenu));
      await tester.pumpAndSettle();
      expect(find.text(item), findsNothing);
      await tester.tap(find.text(menu));
      await tester.pumpAndSettle();
      expect(find.text(menu), findsNothing);
      // On screen, under the ⋮ button.
      expect(tester.getRect(find.text(item)).right, lessThan(400));
      expect(tester.getRect(find.text(item)).left, greaterThan(100));
      await tester.tapAt(const Offset(5, 800));
      await tester.pumpAndSettle();
      expect(find.text(item), findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
