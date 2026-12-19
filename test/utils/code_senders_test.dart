import 'package:fluffychat/utils/code_senders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds verification codes', () {
    expect(
      extractCode("PayPal: 881727 is your security code. Don't share it."),
      '881727',
    );
    expect(
      extractCode('Commerce Bank: 147256 is your security code.'),
      '147256',
    );
    expect(extractCode('Your verification code is 4821'), '4821');
    expect(
      extractCode('UPS: Delivered your package on 12/18 at 1:24 PM'),
      isNull,
    );
    expect(extractCode('Call 719-555-0100 about your code'), isNull);
    expect(extractCode('Your appointment is at 4:30 PM'), isNull);
  });
}
