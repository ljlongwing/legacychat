// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/transcribe.dart';

/// LJ fork: may synced drafts, saved-message text and contact notes be kept
/// (unencrypted) in account data on the server? 'auto' = only on a server
/// that runs the LegacyChat add-ons (i.e. one the user runs themselves).
bool serverCopiesAllowed() => switch (AppSettings.serverCopies.value) {
  'on' => true,
  'off' => false,
  _ => transcribeAvailable,
};
