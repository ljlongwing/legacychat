// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/user_idle.dart'
    if (dart.library.js_interop) 'package:fluffychat/utils/web_stubs.dart';
import 'package:flutter/widgets.dart';

/// Whether someone is looking at LegacyChat: its window has the focus, and
/// there was keyboard or mouse input in the last 2 minutes (an unattended
/// laptop left on a chat marked 5 AM alerts read, 2026-12-13).
///
/// The open chat is marked read, and doesn't notify, only while this is true.
bool userPresent(AppLifecycleState? state, {Duration? idle}) =>
    // Windows reports no state until the window first gains or loses focus
    // (null right after a restart): a chat the user just opened is on screen.
    (state == AppLifecycleState.resumed ||
        (PlatformInfos.isDesktop && state == null)) &&
    (idle ?? systemIdleTime() ?? Duration.zero) <= const Duration(minutes: 2);
