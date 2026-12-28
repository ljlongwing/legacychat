// ignore_for_file: invalid_use_of_internal_member

import 'dart:convert';

import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  const type = 'com.beeper.room_features';
  final roomId = RoomId('!1234:fakeServer.notExisting');

  Event features(Room room, String eventId, int caption) => Event(
    room: room,
    type: type,
    eventId: EventId(eventId),
    senderId: UserId('@bot:fakeServer.notExisting'),
    originServerTs: DateTime(2026),
    stateKey: 'bridge',
    content: {
      'file': {
        'm.image': {'caption': caption},
      },
    },
  );

  Future<void> sync(Client client, Event event) => client.handleSync(
    SyncUpdate(
      nextBatch: '',
      rooms: RoomsUpdate(
        join: {
          roomId: JoinedRoomUpdate(state: [event]),
        },
      ),
    ),
  );

  test('settings saved before the app used them are found', () async {
    final client = await prepareTestClient();
    await client.abortSync();
    await sync(client, features(Room(id: roomId, client: client), r'$a', -2));

    // An update makes the type one that is loaded at start.
    client.importantStateEvents.add(type);
    final room = Room(id: roomId, client: client);
    expect(room.rejectsCaption('m.image'), isFalse);
    await room.postLoad();
    expect(room.rejectsCaption('m.image'), isTrue);

    // The old copy doesn't replace a newer one.
    final newer = Room(id: roomId, client: client);
    newer.setState(features(newer, r'$b', 2));
    await newer.postLoad();
    expect(newer.rejectsCaption('m.image'), isFalse);
  });

  test('a copied picture sends its caption alone where refused', () async {
    final client = await prepareTestClient();
    await client.abortSync();
    await sync(client, features(Room(id: roomId, client: client), r'$a', -2));
    final room = client.getRoomById(roomId)!;
    List<Map> sent() => [
      for (final MapEntry(:key, :value)
          in FakeMatrixApi.calledEndpoints.entries)
        if (key.contains('/send/m.room.message/'))
          for (final body in value) jsonDecode(body as String) as Map,
    ];
    final picture = {
      'msgtype': 'm.image',
      'body': 'a caption',
      'filename': 'a.jpg',
      'url': 'mxc://a/b',
    };

    await room.sendCopy(picture);
    expect(sent().map((m) => (m['msgtype'], m['body'])), [
      ('m.image', 'a.jpg'),
      ('m.text', 'a caption'),
    ]);
    expect(picture['body'], 'a caption');

    // Captions allowed: one message, as it was.
    FakeMatrixApi.calledEndpoints.clear();
    room.setState(features(room, r'$b', 2));
    await room.sendCopy(picture);
    expect(sent().single['body'], 'a caption');
  });

  test('a location goes as a map link where the bridge refuses it', () async {
    final client = await prepareTestClient();
    await client.abortSync();
    final room = Room(id: roomId, client: client);
    const geo = 'geo:51.50,-0.12;u=12.5';
    expect(room.locationLink(geo), isNull); // not bridged

    void level(int? level) => room.setState(
      features(room, '\$l$level', 2)
        ..content.addAll({'location_message': ?level}),
    );
    const link = 'https://maps.google.com/?q=51.50,-0.12';
    level(null); // texts don't mention locations at all
    expect(room.locationLink(geo), link);
    expect(room.locationLink('nonsense'), isNull);
    level(-2);
    expect(room.locationLink(geo), link);
    level(2);
    expect(room.locationLink(geo), isNull);

    level(null);
    FakeMatrixApi.calledEndpoints.clear();
    await room.sendCopy({'msgtype': 'm.location', 'body': 'x', 'geo_uri': geo});
    final sent = FakeMatrixApi.calledEndpoints.entries
        .singleWhere((e) => e.key.contains('/send/m.room.message/'))
        .value;
    final body = jsonDecode(sent.single as String) as Map;
    expect((body['msgtype'], body['body']), ('m.text', link));
  });
}
