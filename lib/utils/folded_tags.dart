// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: tags the user folded into one row in All chats. Kept in account
// data so every device shows the same folders.

import 'package:matrix/matrix.dart';

const _foldedTagsType = 'io.github.ljlongwing.folded_tags';

extension FoldedTags on Client {
  List<String> get foldedTags =>
      (accountData[_foldedTagsType]?.content['tags'] as List?)
          ?.whereType<String>()
          .toList() ??
      [];

  Future<void> setTagFolded(String tag, bool folded) {
    final tags = foldedTags..remove(tag);
    if (folded) tags.add(tag);
    return setAccountData(userID!, _foldedTagsType, {'tags': tags});
  }
}
