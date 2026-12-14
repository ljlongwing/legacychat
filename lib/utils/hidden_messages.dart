// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// LJ fork: "Hide for me" (Beeper's "Remove from Beeper"): messages hidden
/// only in the user's own view, on all their devices. Nothing is deleted and
/// nobody else sees a change. Kept in room account data.
extension HiddenMessages on Room {
  static const _key = 'tech.mylegacy.hidden_events';

  Set<String> get hiddenForMe {
    final ids = roomAccountData[_key]?.content['ids'];
    return ids is List ? ids.whereType<String>().toSet() : const {};
  }

  Future<void> setHiddenForMe(Set<String> ids) => client.setAccountDataPerRoom(
    client.userID!,
    id,
    _key,
    {'ids': ids.toList()},
  );
}
