import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formats US numbers, leaves others', () {
    expect(formatPhoneNumber('+17195551234'), '(719) 555-1234');
    expect(formatPhoneNumber('37616'), '37616');
    expect(formatPhoneNumber('+447700900123'), '+447700900123');
  });
}
