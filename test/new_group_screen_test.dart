// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/pages/new_group/new_group.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' hide Client;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

/// Create group with a bridge that needs a name, and many contacts.
void main() {
  late Client client;
  final made = <Map>[];

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient(loggedIn: true);
    client.backgroundSync = false;
    await client.abortSync();

    client.httpClient = MockClient((request) async {
      final path = request.url.path;
      Response json(Object body) => Response(jsonEncode(body), 200);
      if (path == '/_lj/bridges') {
        return json({
          'bridges': ['signal'],
        });
      }
      if (path.endsWith('/v3/whoami')) {
        return json({
          'logins': [1],
          'network': {'displayname': 'Signal'},
        });
      }
      if (path.endsWith('/v3/capabilities')) {
        return json({
          'group_creation': {
            'group': {
              'name': {'allowed': true, 'required': true, 'max_length': 32},
              'participants': {'allowed': true},
            },
          },
        });
      }
      if (path.endsWith('/v3/contacts')) {
        return json({
          'contacts': [
            for (var i = 100; i < 220; i++) {'id': 'id$i', 'name': 'Friend $i'},
          ],
        });
      }
      if (path.endsWith('/v3/create_group/group')) {
        made.add(jsonDecode(request.body) as Map);
        return Response(jsonEncode({'error': 'Signal said no'}), 400);
      }
      return Response('{}', 404);
    });
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      FluffyChatApp(
        clients: [client],
        store: await SharedPreferences.getInstance(),
        appLockSettings: (pincode: null, useBiometrics: false),
        locale: const Locale('en'),
        testWidget: InheritedGoRouter(
          goRouter: FluffyChatApp.router,
          child: Navigator(
            onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => page),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a group on a network that needs a name', (tester) async {
    await open(tester, const NewGroup());
    final contacts = find.textContaining(RegExp(r'^Friend \d+$'));
    expect(contacts, findsNWidgets(NewGroupController.maxShownContacts));
    expect(find.textContaining('to find more contacts'), findsOneWidget);

    await tester.tap(find.text('Friend 100'));
    await tester.tap(find.text('Friend 101'));
    await settle(tester);
    expect(find.text('Group chat on Signal'), findsOneWidget);
    expect(find.text('Needed on Signal'), findsOneWidget);

    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(find.text('A group on Signal needs a name.'), findsOneWidget);
    expect(made, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'Hikers');
    await tester.tap(find.text('Create'));
    await settle(tester);
    expect(made.single, {
      'participants': ['id100', 'id101'],
      'name': {'name': 'Hikers'},
    });
    // Refused: still here, with the picks, to try again.
    final page = tester.state<NewGroupController>(find.byType(NewGroup));
    expect(page.loading, false);
    expect(page.selectedContacts, hasLength(2));
  });

  testWidgets('adding people never leaves an empty Create group screen', (
    tester,
  ) async {
    // Its people aren't on a network that can make groups.
    const id = '!726s6s6q:example.com';
    expect(client.getRoomById(RoomId(id)), isNotNull);
    await open(tester, const NewGroup(fromRoomId: id));
    expect(find.textContaining("Can't add people here"), findsOneWidget);
    expect(
      FluffyChatApp.router.routeInformationProvider.value.uri.path,
      '/rooms/$id',
    );
  });
}
