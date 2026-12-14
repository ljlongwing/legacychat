import 'package:fluffychat/utils/private_search/search_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final key = SearchTokens.keyFromBackupSecret('backup-secret');

  bool found(String message, String query) {
    final index = SearchTokens.tokens(
      key,
      SearchTokens.indexPieces(message),
    ).toSet();
    final needed = SearchTokens.tokens(key, SearchTokens.queryPieces(query));
    return needed.isNotEmpty && needed.every(index.contains);
  }

  test('whole, start and middle of words match', () {
    expect(found('Can you grab a Milkshake?', 'milk'), isTrue);
    expect(found('Can you grab a Milkshake?', 'shake'), isTrue);
    expect(found('Can you grab a Milkshake?', 'MILKSHAKE'), isTrue);
    expect(found('Call 719-555-0142', '0142'), isTrue);
    expect(found('Can you grab a Milkshake?', 'gr'), isTrue);
    expect(found('Café opens at 9', 'café'), isTrue);
  });

  test('all query words needed; wrong words do not match', () {
    expect(found('pick up milk and eggs', 'milk eggs'), isTrue);
    expect(found('pick up milk', 'milk eggs'), isFalse);
    expect(found('pick up milk', 'bread'), isFalse);
    expect(found('grab a burger', 'ab'), isFalse); // 2 letters = word start
  });

  test('device check drops chance matches', () {
    // pieces "mil"+"ilk" exist across words, but the text lacks "milk"
    expect(SearchTokens.matches('mild silk', ['milk']), isFalse);
    expect(SearchTokens.matches('Milkshake', ['milk']), isTrue);
  });

  test('keys differ per secret; tokens are 8 bytes, not the word', () {
    final other = SearchTokens.keyFromBackupSecret('another-secret');
    expect(
      SearchTokens.token(key, 't:mil'),
      isNot(SearchTokens.token(other, 't:mil')),
    );
    final t = SearchTokens.token(key, 'w:milk');
    expect(t.length, 11);
    expect(t.contains('milk'), isFalse);
    expect(
      SearchTokens.fingerprint(key),
      isNot(SearchTokens.fingerprint(other)),
    );
  });

  test('one-letter queries match nothing', () {
    expect(SearchTokens.queryPieces('a'), isEmpty);
  });

  test('snippet marks query words', () {
    expect(
      SearchTokens.snippet('Can you grab a Milkshake?', ['milk']),
      'Can you grab a [[Milk]]shake?',
    );
  });
}
