import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/mcp_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('only the right key from a local origin gets in', () {
    expect(LegacyMcp.allowed('Bearer k', null, 'k'), isTrue);
    expect(LegacyMcp.allowed('Bearer k', 'http://localhost:3000', 'k'), isTrue);
    expect(LegacyMcp.allowed('Bearer x', null, 'k'), isFalse);
    expect(LegacyMcp.allowed(null, null, 'k'), isFalse);
    expect(LegacyMcp.allowed('Bearer ', null, ''), isFalse);
    expect(LegacyMcp.allowed('Bearer k', 'https://evil.example', 'k'), isFalse);
  });

  test('JSON-RPC replies', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final mcp = LegacyMcp(
      Client(
        'mcp-test',
        database: await MatrixSdkDatabase.init(
          'test',
          database: await databaseFactoryFfi.openDatabase(':memory:'),
          sqfliteFactory: databaseFactoryFfi,
        ),
      ),
    );
    final init = await mcp.handle({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {'protocolVersion': '2025-06-18'},
    });
    expect((init!['result'] as Map)['protocolVersion'], '2025-06-18');
    expect(
      await mcp.handle({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      }),
      isNull,
    );
    final tools = await mcp.handle({'id': 2, 'method': 'tools/list'});
    expect(
      ((tools!['result'] as Map)['tools'] as List).map((t) => t['name']),
      containsAll([
        'list_chats',
        'read_messages',
        'search_messages',
        'send_message',
      ]),
    );
    final send = await mcp.handle({
      'id': 3,
      'method': 'tools/call',
      'params': {
        'name': 'send_message',
        'arguments': {'chat_id': '!x:y', 'text': 'hi'},
      },
    });
    expect((send!['result'] as Map)['isError'], isTrue);
    expect(
      (await mcp.handle({'id': 4, 'method': 'nope'}))!['error'],
      isNotNull,
    );
  });
}
