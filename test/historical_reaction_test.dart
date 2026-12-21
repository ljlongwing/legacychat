// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'a reaction flagged historical does not become the last event',
    () async {
      final client = Client(
        'historical_reaction',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
          sqfliteFactory: databaseFactoryFfi,
        ),
        roomPreviewLastEvents: {EventTypes.Reaction},
      );
      const roomId = '!r:example.org';
      MatrixEvent ev(String id, String type, Map<String, Object?> content) =>
          MatrixEvent(
            eventId: EventId(id),
            type: type,
            content: content,
            senderId: UserId('@g:example.org'),
            originServerTs: DateTime.now(),
          );
      Future<void> sync(List<MatrixEvent> events) => client.handleSync(
        SyncUpdate(
          nextBatch: 'x',
          rooms: RoomsUpdate(
            join: {
              roomId: JoinedRoomUpdate(
                timeline: TimelineUpdate(events: events),
              ),
            },
          ),
        ),
      );
      const target = {
        'rel_type': 'm.annotation',
        'event_id': r'$m',
        'key': '👍',
      };

      await sync([
        ev(r'$m', EventTypes.Message, {'msgtype': 'm.text', 'body': 'hi'}),
        ev(r'$old', EventTypes.Reaction, {
          'm.relates_to': target,
          'org.matrix.msc2716.historical': true,
        }),
      ]);
      expect(client.getRoomById(RoomId(roomId))!.lastEvent!.eventId, r'$m');

      await sync([
        ev(r'$new', EventTypes.Reaction, {'m.relates_to': target}),
      ]);
      expect(client.getRoomById(RoomId(roomId))!.lastEvent!.eventId, r'$new');
    },
  );
}
