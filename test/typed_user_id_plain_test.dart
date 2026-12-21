// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  testWidgets('a typed-out user ID is plain text, not a pill', (tester) async {
    final client = await tester.runAsync(
      () async => Client(
        'typed_id',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
          sqfliteFactory: databaseFactoryFfi,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: HtmlMessage(
            html:
                '<a href="https://matrix.to/#/@lindar:example.org">@lindar:example.org</a> pw',
            room: Room(id: RoomId('!r:example.org'), client: client!),
            textColor: Colors.black,
            fontSize: 14,
            linkStyle: const TextStyle(color: Colors.blue),
            onOpen: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(
      const Duration(seconds: 1),
    ); // the message lays out a frame late
    expect(find.byType(MatrixPill), findsNothing);
    expect(
      find.textContaining('@lindar:example.org pw', findRichText: true),
      findsOneWidget,
    );
  });
}
