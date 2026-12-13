import 'package:fluffychat/utils/verification_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('finds one-time codes', () {
    expect(VerificationCode.find('Your verification code is 482913'), '482913');
    expect(
      VerificationCode.find('G-123456 is your Google verification code'),
      '123456',
    );
    expect(
      VerificationCode.find('Your Chase one-time code: 1234. Don\'t share it.'),
      '1234',
    );
    expect(VerificationCode.find('Use 123-456 to sign in'), '123456');
    expect(
      VerificationCode.find('Amazon: 82745193 is your security code'),
      '82745193',
    );
  });

  test('ignores ordinary messages and non-codes', () {
    expect(VerificationCode.find('Running late, be there at 5'), isNull);
    expect(VerificationCode.find('See you at 1230 tomorrow'), isNull);
    expect(
      VerificationCode.find('Your code: call 303-555-1234 for help'),
      isNull,
    );
    expect(VerificationCode.find('Promo code saves \$2500.00 today'), isNull);
    expect(VerificationCode.find('Sign in at 12:30'), isNull);
  });
}
