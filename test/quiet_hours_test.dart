// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/quiet_hours.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  DateTime at(int h, int m) => DateTime(2026, 12, 14, h, m);
  test('overnight range wraps midnight', () {
    const from = 22 * 60, to = 7 * 60;
    expect(inQuietHours(at(23, 0), from, to), true);
    expect(inQuietHours(at(3, 0), from, to), true);
    expect(inQuietHours(at(7, 0), from, to), false);
    expect(inQuietHours(at(12, 0), from, to), false);
  });
  test('daytime range and off', () {
    expect(inQuietHours(at(13, 0), 12 * 60, 14 * 60), true);
    expect(inQuietHours(at(15, 0), 12 * 60, 14 * 60), false);
    expect(inQuietHours(at(13, 0), -1, -1), false);
  });
}
