import 'package:fluffychat/utils/emoticons.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('convertEmoticons', () {
    expect(convertEmoticons('hi :D'), 'hi 😃');
    expect(convertEmoticons(':) ok :('), '🙂 ok 🙁');
    expect(convertEmoticons('see http://x.com :/'), 'see http://x.com 😕');
    expect(convertEmoticons('a:)b'), 'a:)b');
    expect(convertEmoticons('code `:)`'), 'code `:)`');
  });
  test('EmoticonFormatter converts on space', () {
    final f = EmoticonFormatter();
    TextEditingValue v(String t) => TextEditingValue(
      text: t,
      selection: TextSelection.collapsed(offset: t.length),
    );
    final out = f.formatEditUpdate(v('yay :D'), v('yay :D '));
    expect(out.text, 'yay 😃 ');
    expect(out.selection.baseOffset, out.text.length);
    expect(f.formatEditUpdate(v('yay'), v('yay ')).text, 'yay ');
  });
}
