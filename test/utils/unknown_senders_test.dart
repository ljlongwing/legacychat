import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone-number names', () {
    expect(isPhoneNumberName('(832) 343-8307'), true);
    expect(isPhoneNumberName('+1 832 343 8307'), true);
    expect(isPhoneNumberName('+18323438307'), true);
    expect(isPhoneNumberName('72975'), false); // short code
    expect(isPhoneNumberName('Robert'), false);
    expect(isPhoneNumberName('Mom 2'), false);
  });
}
