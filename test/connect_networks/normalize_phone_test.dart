import 'package:fluffychat/pages/connect_networks/connect_networks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalizePhone', () {
    expect(normalizePhone('(719) 555-0100'), '+17195550100');
    expect(normalizePhone('1-719-555-0100'), '+17195550100');
    expect(normalizePhone('+1 719.555.0100'), '+17195550100');
    expect(normalizePhone('+44 20 7946 0000'), '+442079460000');
    expect(normalizePhone(''), '');
  });
}
