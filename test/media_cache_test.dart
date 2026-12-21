import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test(
    'a picture without a stated size is cached for offline viewing',
    () async {
      final dir = await Directory.systemTemp.createTemp('lc_media_test');
      addTearDown(() => dir.delete(recursive: true));
      final client = Client(
        'media_cache_test',
        // Only /versions is asked (for the download URL); the file itself
        // comes from downloadCallback.
        httpClient: MockClient(
          (_) async => http.Response('{"versions":["v1.11"]}', 200),
        ),
        database: await MatrixSdkDatabase.init(
          'media_cache_test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
          sqfliteFactory: databaseFactoryFfi,
          maxFileSize: 10 * 1000 * 1000,
          fileStorageLocation: dir.uri,
        ),
      );
      client.homeserver = Uri.parse('https://x');
      final event = Event(
        content: {
          'msgtype': MessageTypes.Image,
          'body': 'photo.jpg',
          'url': 'mxc://x/photo',
          'info': {'mimetype': 'image/jpeg'}, // no 'size', as some bridges send
        },
        type: EventTypes.Message,
        eventId: EventId(r'$img'),
        senderId: UserId('@ang:x'),
        originServerTs: DateTime.now(),
        room: Room(id: RoomId('!r:x'), client: client),
      );
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      final online = await event.downloadAndDecryptAttachment(
        downloadCallback: (_) async => bytes,
      );
      expect(online.bytes, bytes);

      // Offline: from the device only.
      final offline = await event.downloadAndDecryptAttachment(
        fromLocalStoreOnly: true,
      );
      expect(offline.bytes, bytes);
    },
  );
}
