// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/draft_sync.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('newer draft wins', () {
    expect(pickDraft('pc', 100, ('phone', 200)), 'phone');
    expect(pickDraft('pc', 300, ('phone', 200)), 'pc');
    // sent on another device after this one typed: cleared
    expect(pickDraft('pc', 100, ('', 200)), '');
    expect(pickDraft(null, 0, null), '');
    expect(pickDraft('pc', 0, null), 'pc');
  });
}
