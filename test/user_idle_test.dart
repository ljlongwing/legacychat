import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fluffychat/utils/user_idle.dart';

void main() {
  test('systemIdleTime reads a sane value on Windows, null elsewhere', () {
    final idle = systemIdleTime();
    if (!Platform.isWindows) return expect(idle, isNull);
    expect(idle, isNotNull);
    expect(idle!.isNegative, isFalse);
    expect(idle < const Duration(days: 50), isTrue);
    // ignore: avoid_print
    print('idle now: $idle');
  });
}
