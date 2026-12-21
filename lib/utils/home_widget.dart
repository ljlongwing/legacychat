// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: feeds the Android home-screen widget (HomeWidget.kt): pinned
// chats with their unread state, and the number of unread chats.

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/pages/chat_list/pinned_chats_row.dart';
import 'package:fluffychat/utils/custom_chat_avatar.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/notifications/notification_avatar_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

class HomeWidget {
  static const _channel = MethodChannel(
    'io.github.ljlongwing.legacychat/widget',
  );
  static String? _last;
  static Timer? _timer;

  /// Bumped when a widget tap wants a chat opened; get it with [takeRoom].
  static final openRequests = ValueNotifier<int>(0);

  static StreamSubscription? listen(Client client) {
    if (!PlatformInfos.isAndroid) return null;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') openRequests.value++;
    });
    void schedule() {
      _timer?.cancel();
      _timer = Timer(const Duration(seconds: 10), () => _push(client));
    }

    schedule();
    return client.onSync.stream.listen((_) => schedule());
  }

  static Future<String?> takeRoom() async => PlatformInfos.isAndroid
      ? _channel.invokeMethod<String>('takeRoom')
      : null;

  static Future<void> _push(Client client) async {
    final rooms = client.rooms
        .where((r) => r.membership == Membership.join)
        .toList();
    bool unread(Room r) =>
        [r, ...client.mergedWith(r.id)].any((m) => m.isUnreadOrInvited);
    final pinned = PinnedChatsRow.sortByPinOrder(
      rooms.where((r) => r.isFavourite).toList().collapseMerged(),
    ).take(20).toList();
    // Picture files for the pictures widget (cached; the same files
    // notifications use).
    final avatars = await Future.wait([
      for (final r in pinned) client.getIosNotificationAvatar(r.displayAvatar),
    ]);
    final json = jsonEncode({
      'unread': rooms.collapseMerged().where((r) => r.isUnreadOrInvited).length,
      'chats': [
        for (final (i, r) in pinned.indexed)
          {
            'id': r.id,
            'avatar': ?avatars[i],
            'name': r.mergedDisplayname(const MatrixDefaultLocalizations()),
            'unread': unread(r),
          },
      ],
    });
    if (json == _last) return;
    _last = json;
    try {
      await _channel.invokeMethod('update', json);
    } catch (e) {
      Logs().w('[HomeWidget] update failed', e);
    }
  }
}
