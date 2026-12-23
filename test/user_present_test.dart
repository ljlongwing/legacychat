// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/user_present.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only a focused window with someone at it counts as looking', () {
    bool at(AppLifecycleState? s, int minutes) =>
        userPresent(s, idle: Duration(minutes: minutes));
    expect(at(AppLifecycleState.resumed, 0), true);
    expect(at(AppLifecycleState.resumed, 3), false, reason: 'away');
    // Another window has the focus, or minimized.
    expect(at(AppLifecycleState.inactive, 0), false);
    expect(at(AppLifecycleState.hidden, 0), false);
  });
}
