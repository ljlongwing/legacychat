import 'package:fluffychat/utils/message_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('links with and without http', () {
    expect(looksLikeLink('see https://x.y/z'), true);
    expect(looksLikeLink('go to www.example.org'), true);
    expect(looksLikeLink('squareup.com/receipt'), true);
    expect(looksLikeLink('Meet at 3.30 ok?'), false);
    expect(looksLikeLink('no link here.'), false);
  });
}
