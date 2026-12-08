// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: a picture the user chose for a chat. Only this account sees it
/// (account data, not the room avatar), so bridges can't overwrite it.
extension CustomChatAvatar on Room {
  static const accountDataType = 'tech.mylegacy.chat_avatars';

  Map<String, Object?> get _customAvatars =>
      client.accountData[accountDataType]?.content ?? const {};

  /// The chosen picture of this chat or of any chat merged with it.
  Uri? get customAvatar {
    final avatars = _customAvatars;
    for (final id in [
      this.id,
      ...client.mergedWith(this.id).map((r) => r.id),
    ]) {
      final url = avatars[id];
      if (url is String) return Uri.tryParse(url);
    }
    return null;
  }

  /// What to show as this chat's picture.
  Uri? get displayAvatar => customAvatar ?? avatar;

  /// Sets (or with null, clears) the picture for this chat and its merged
  /// chats.
  Future<void> setCustomAvatar(Uri? mxc) {
    final avatars = Map<String, Object?>.of(_customAvatars);
    avatars.remove(id);
    for (final other in client.mergedWith(id)) {
      avatars.remove(other.id);
    }
    if (mxc != null) avatars[id] = mxc.toString();
    return client.setAccountData(client.userID!, accountDataType, avatars);
  }
}
