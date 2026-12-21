// ignore_for_file: depend_on_referenced_packages

// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Room room;
  late Client client;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    client = Client(
      'test',
      database: await MatrixSdkDatabase.init(
        'test',
        database: await databaseFactoryFfi.openDatabase(':memory:'),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    room = Room(id: RoomId('!r:x'), client: client);
  });

  Event ev(String id, String type, Map<String, Object?> content, int ts) =>
      Event(
        eventId: EventId(id),
        type: type,
        content: content,
        senderId: UserId('@gmessagesbot:x'),
        originServerTs: DateTime.fromMillisecondsSinceEpoch(ts),
        room: room,
      );
  Event status(String id, String s, int ts) =>
      ev(id, 'com.beeper.message_send_status', {
        'status': s,
        'm.relates_to': {'rel_type': 'm.reference', 'event_id': '\$video'},
      }, ts);
  final notice = {
    'msgtype': 'm.notice',
    'body': '⚠️ Your message was not bridged: generic carrier error',
    'm.relates_to': {
      'm.in_reply_to': {'event_id': '\$video'},
    },
  };

  test('warning hidden once the message later succeeds', () {
    final newestFirst = [
      status('s2', 'SUCCESS', 3),
      ev('n', 'm.room.message', notice, 2),
      status('s1', 'FAIL_RETRIABLE', 1),
    ];
    expect(
      newestFirst.filterByVisibleInGui().map((e) => e.eventId),
      isNot(contains('n')),
    );
  });

  test('warning kept while the message is still failed', () {
    final newestFirst = [
      ev('n', 'm.room.message', notice, 2),
      status('s1', 'FAIL_RETRIABLE', 1),
    ];
    expect(
      newestFirst.filterByVisibleInGui().map((e) => e.eventId),
      contains('n'),
    );
  });

  test(
    'chat-list preview drops the warning once the message succeeds',
    () async {
      Map<String, Object?> raw(
        String id,
        String type,
        Map<String, Object?> c,
        int ts,
      ) => {
        'event_id': id,
        'type': type,
        'content': c,
        'sender': '@gmessagesbot:x',
        'origin_server_ts': ts,
      };
      Future<void> sync(List<Map<String, Object?>> events) => client.handleSync(
        SyncUpdate.fromJson({
          'next_batch': 'x',
          'rooms': {
            'join': {
              '!p:x': {
                'timeline': {'events': events},
              },
            },
          },
        }),
      );
      await sync([
        raw(r'$video', 'm.room.message', {
          'msgtype': 'm.text',
          'body': 'hi',
        }, 1),
        raw(r'$n', 'm.room.message', notice, 2),
      ]);
      final r = client.getRoomById(RoomId('!p:x'))!;
      expect(r.lastEvent?.eventId, r'$n');
      await sync([
        raw(r'$s', 'com.beeper.message_send_status', {
          'status': 'SUCCESS',
          'm.relates_to': {'rel_type': 'm.reference', 'event_id': r'$video'},
        }, 3),
      ]);
      expect(r.lastEvent?.eventId, r'$video');
    },
  );
}
