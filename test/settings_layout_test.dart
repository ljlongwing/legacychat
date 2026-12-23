// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/settings_chat/settings_chat.dart';
import 'package:fluffychat/pages/settings_notifications/settings_notifications.dart';
import 'package:fluffychat/pages/settings_security/settings_security.dart';
import 'package:fluffychat/pages/settings_style/settings_style.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/settings_section_header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

/// The group heading a setting sits under says whether it applies to this
/// device or to every device, so each one must sit under the right kind.
void main() {
  late Client client;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
    client.backgroundSync = false;
  });

  final pages = <Widget, ({List<String> here, List<String> everywhere})>{
    const SettingsStyle(): (
      here: ['Dark', 'Your messages', 'Font size', 'Line between chats'],
      everywhere: ['Set wallpaper'],
    ),
    const SettingsChat(): (
      here: ['Security codes folder', 'Link previews', 'Send on enter'],
      everywhere: ['Snippets', 'Custom emojis and stickers'],
    ),
    const SettingsNotifications(): (
      here: ['Notifications on this device', 'Notifications for old messages'],
      everywhere: ['Always notify', 'Add keyword alert', 'All notifications'],
    ),
    const SettingsSecurity(): (
      here: ['Send read receipts', 'Device identity key'],
      everywhere: ['Blocked users', 'Your public key'],
    ),
  };

  for (final MapEntry(key: page, value: expected) in pages.entries) {
    testWidgets('$page: settings sit under the right scope', (tester) async {
      // A narrow phone; tall enough to lay out the whole page.
      tester.view.physicalSize = const Size(360, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final store = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        FluffyChatApp(
          clients: [client],
          store: store,
          appLockSettings: (pincode: null, useBiometrics: false),
          locale: const Locale('en'),
          testWidget: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => page),
          ),
        ),
      );
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 300));
      }

      final headers = find.byType(SettingsSectionHeader);
      bool allDevicesAt(String title) {
        final y = tester.getTopLeft(find.text(title)).dy;
        final above = headers.evaluate().where(
          (e) => tester.getTopLeft(find.byWidget(e.widget)).dy < y,
        );
        return (above.last.widget as SettingsSectionHeader).allDevices;
      }

      for (final title in expected.here) {
        expect(allDevicesAt(title), false, reason: title);
      }
      for (final title in expected.everywhere) {
        expect(allDevicesAt(title), true, reason: title);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }
}
