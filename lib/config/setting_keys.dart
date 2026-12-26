// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:async/async.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:managed_configurations/managed_configurations.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSettings<T> {
  textMessageMaxLength<int>('textMessageMaxLength', 16384),

  /// Max lines for unselected HTML/text bubbles; 0 = unlimited (no fade).
  messagePreviewMaxLines<int>('chat.fluffy.message_preview_max_lines', 50),
  audioRecordingNumChannels<int>('audioRecordingNumChannels', 1),
  audioRecordingAutoGain<bool>('audioRecordingAutoGain', true),
  audioRecordingEchoCancel<bool>('audioRecordingEchoCancel', false),
  audioRecordingNoiseSuppress<bool>('audioRecordingNoiseSuppress', true),
  audioRecordingBitRate<int>('audioRecordingBitRate', 64000),
  audioRecordingSamplingRate<int>('audioRecordingSamplingRate', 48000),
  showNoGoogle<bool>('chat.fluffy.show_no_google', false),
  unifiedPushRegistered<bool>('chat.fluffy.unifiedpush.registered', false),
  unifiedPushEndpoint<String>('chat.fluffy.unifiedpush.endpoint', ''),
  pushNotificationsGatewayUrl<String>(
    'pushNotificationsGatewayUrl',
    'https://push.mylegacy.tech/_matrix/push/v1/notify',
  ),
  pushNotificationsPusherFormat<String>(
    'pushNotificationsPusherFormat',
    'event_id_only',
  ),
  renderHtml<bool>('chat.fluffy.renderHtml', true),
  fontSizeFactor<double>('chat.fluffy.font_size_factor', 1.0),
  // LJ fork: chat list profile picture size, × the 34 px default.
  avatarSizeFactor<double>('lj.avatar_size_factor', 1.0),
  // LJ fork: user-dragged width of the chat list column.
  chatListWidth<double>('lj.chat_list_width', 380.0),
  // LJ fork: user's own KLIPY key for GIF search; empty = built-in key.
  klipyApiKey<String>('io.github.ljlongwing.klipy_api_key', ''),
  showUnreadCounts<bool>('io.github.ljlongwing.show_unread_counts', false),
  // LJ fork: verification-code texts from short codes go in one folder row.
  codesFolder<bool>('io.github.ljlongwing.codes_folder', true),
  notCodeSenders<String>('io.github.ljlongwing.not_code_senders', ''),
  // LJ fork: codes older than a day leave the chat list (still searchable).
  // LJ fork: a new reaction pops on its message (message_reactions.dart).
  reactionAnimations<bool>('io.github.ljlongwing.reaction_animations', true),
  hideOldCodes<bool>('io.github.ljlongwing.hide_old_codes', true),
  // LJ fork: chats from numbers not in contacts share one folder row.
  unknownFolder<bool>('io.github.ljlongwing.unknown_folder', true),
  // LJ fork: other short-code senders (store sales, alerts) share one folder row.
  promotionsFolder<bool>('io.github.ljlongwing.promotions_folder', true),
  notPromotionSenders<String>('io.github.ljlongwing.not_promotion_senders', ''),
  // LJ fork: chat list row separation: a thin line, and/or every other row shaded.
  rowDividers<bool>('io.github.ljlongwing.row_dividers', true),
  rowShading<bool>('io.github.ljlongwing.row_shading', false),
  // LJ fork: newest-message bubble over pinned chats; off = bold name + dot only.
  pinnedPreview<bool>('io.github.ljlongwing.pinned_preview', true),
  // LJ fork: per-device notification switch (local only; push rules stay account-wide).
  deviceNotifications<bool>('io.github.ljlongwing.device_notifications', true),
  // LJ fork: per-device quiet hours, minutes after midnight, -1 = off.
  quietHoursFrom<int>('io.github.ljlongwing.quiet_hours_from', -1),
  quietHoursTo<int>('io.github.ljlongwing.quiet_hours_to', -1),
  // LJ fork: per-device "only pinned chats notify" (mentions still do).
  // LJ fork: the user OK'd sending text to the server's AI (ai_assist.dart).
  aiConsent<bool>('io.github.ljlongwing.ai_consent', false),
  // LJ fork: Android/iOS keep syncing in the background (matrix.dart).
  syncInBackground<bool>('io.github.ljlongwing.sync_in_background', true),
  favoritesOnly<bool>('io.github.ljlongwing.favorites_only', false),
  // LJ fork options (Settings → Notifications and Chat).
  // Minutes; older messages don't notify (bridge backfill). 0 = notify all.
  oldNotifyCutoff<int>('io.github.ljlongwing.old_notify_cutoff', 60),
  // auto | on | off, see lib/utils/legacy_options.dart.
  serverCopies<String>('io.github.ljlongwing.server_copies', 'auto'),
  linkPreviews<bool>('io.github.ljlongwing.link_previews', true),
  trustBridgeBots<bool>('io.github.ljlongwing.trust_bridge_bots', true),
  incognito<bool>('io.github.ljlongwing.incognito', false),
  networkSounds<String>('io.github.ljlongwing.network_sounds', '{}'),
  mcpServer<bool>('io.github.ljlongwing.mcp_server', false),
  mcpAllowSend<bool>('io.github.ljlongwing.mcp_allow_send', false),
  mcpToken<String>('io.github.ljlongwing.mcp_token', ''),
  // LJ fork: speak incoming messages (driving): all chats, or these room ids (JSON list).
  // LJ fork: Android quick-reply popup over other apps (quick_reply_popup.dart).
  quickReplyPopup<bool>('io.github.ljlongwing.quick_reply_popup', false),
  autoReadAloud<bool>('io.github.ljlongwing.auto_read_aloud', false),
  autoReadRooms<String>('io.github.ljlongwing.auto_read_rooms', '[]'),
  autoReadSender<bool>('io.github.ljlongwing.auto_read_sender', true),
  autoReadChatName<bool>('io.github.ljlongwing.auto_read_chat_name', true),
  autoReadInDnd<bool>('io.github.ljlongwing.auto_read_in_dnd', false),
  autoReadHeadphones<bool>('io.github.ljlongwing.auto_read_headphones', false),
  // Milliseconds since the epoch, 0 = not paused.
  autoReadPausedUntil<int>('io.github.ljlongwing.auto_read_paused_until', 0),
  // LJ fork: offline texts (lib/utils/local_sms.dart); keys read by LocalSms.kt too.
  offlineSms<bool>('io.github.ljlongwing.offline_sms', false),
  smsNames<String>('io.github.ljlongwing.sms_names', '{}'),
  hideRedactedEvents<bool>('chat.fluffy.hideRedactedEvents', false),
  hideUnknownEvents<bool>('chat.fluffy.hideUnknownEvents', true),
  autoplayImages<bool>('chat.fluffy.autoplay_images', true),
  sendTypingNotifications<bool>('chat.fluffy.send_typing_notifications', true),
  sendPublicReadReceipts<bool>('chat.fluffy.send_public_read_receipts', true),
  swipeRightToLeftToReply<bool>('chat.fluffy.swipeRightToLeftToReply', true),
  sendOnEnter<bool>('chat.fluffy.send_on_enter', false),
  displayNavigationRail<bool>('chat.fluffy.display_navigation_rail', true),
  hideDesktopNavigationRail<bool>('tech.mylegacy.hide_desktop_rail', false),
  // LJ fork: last /_lj/status answer, so Settings shows Networks before the first sync.
  bridgesAvailable<bool>('tech.mylegacy.bridges_available', false),
  shareKeysWith<String>('chat.fluffy.share_keys_with_2', 'all'),
  noEncryptionWarningShown<bool>(
    'chat.fluffy.no_encryption_warning_shown',
    false,
  ),
  displayChatDetailsColumn('chat.fluffy.display_chat_details_column', false),
  // AppConfig-mirrored settings
  applicationName<String>('chat.fluffy.application_name', 'LegacyChat'),
  defaultHomeserver<String>('chat.fluffy.default_homeserver', 'matrix.org'),
  // colorSchemeSeed stored as ARGB int
  colorSchemeSeedInt<int>('chat.fluffy.color_scheme_seed', 0xFF5625BA),
  // LJ fork: chat background / received bubble per theme (ARGB, 0 = default).
  chatBackgroundLight<int>('io.github.ljlongwing.chat_background_light', 0),
  chatBackgroundDark<int>('io.github.ljlongwing.chat_background_dark', 0),
  receivedBubbleLight<int>('io.github.ljlongwing.received_bubble_light', 0),
  receivedBubbleDark<int>('io.github.ljlongwing.received_bubble_dark', 0),
  emojiSuggestionLocale<String>('emoji_suggestion_locale', ''),
  enableSoftLogout<bool>('chat.fluffy.enable_soft_logout', true),
  enableMatrixNativeOIDC<bool>('chat.fluffy.enable_matrix_native_oidc', true),
  presetHomeserver<String>('chat.fluffy.preset_homeserver', ''),
  welcomeText<String>('chat.fluffy.welcome_text', ''),
  website<String>(
    'chat.fluffy.website_url',
    'https://github.com/ljlongwing/legacychat',
  ),
  logoUrl<String>(
    'chat.fluffy.logo_url',
    'https://ljlongwing.github.io/legacychat/favicon.png',
  ),
  privacyPolicy<String>(
    'chat.fluffy.privacy_policy_url',
    'https://github.com/ljlongwing/legacychat/blob/HEAD/PRIVACY.md',
  ),
  tos<String>(
    'chat.fluffy.tos_url',
    'https://github.com/ljlongwing/legacychat/blob/HEAD/LICENSE',
  ),
  sendTimelineEventTimeout<int>('chat.fluffy.send_timeline_event_timeout', 15),
  webNotificationSound<bool>('chat.fluffy.web_notification_sound', true),
  chatFilter<String>('chat.fluffy.chat_filter', 'allChats'),
  hideRoomsInSpaces<bool>('chat.fluffy.hideRoomsInSpaces', false),
  showThumbnailsInTimeline<bool>('chat.fluffy.showThumbnailsInTimeline', true),
  doubleTapToReact<bool>('chat.fluffy.double_tap_to_react', false),
  doubleTapReaction<String>('chat.fluffy.double_tap_reaction', '❤️'),
  benchmarksInLogs<bool>('chat.fluffy.benchmarks_in_logs', false),
  autoSendErrorReports<bool?>('chat.fluffy.auto_send_eror_reports', null),
  knownErrorHashes<List<String>>('chat.fluffy.known_crash_hashes', []),
  // App lock is on, so nothing outside the app shows who wrote or what. Also
  // read by LocalSms.kt; the PIN itself is in secure storage.
  appLockOn<bool>('io.github.ljlongwing.app_lock_on', false),
  recentSearches<List<String>>('io.github.ljlongwing.recent_searches', []),
  checkForUpdates<bool>('chat.fluffy.check_for_updates', true),
  lastUpdateCheckDate<String>('chat.fluffy.last_update_check_date', ''),
  fallbackLiveKitInstance<String>('chat.fluffy.fallback_live_kit_instance', ''),
  roomCreationMaxInvite<int>('chat.fluffy.room_creation_max_invite', 10);

  final String key;
  final T _defaultValue;

  const AppSettings(this.key, this._defaultValue);

  static SharedPreferences get store => _store!;
  static SharedPreferences? _store;

  static Map<String, Object?>? _platformConfiguration;

  T get defaultValue {
    final platformConfig = _platformConfiguration?[name];
    if (platformConfig is T) return platformConfig;
    return _defaultValue;
  }

  static Future<void> reset({bool loadWebConfigFile = true}) async {
    for (final setting in AppSettings.values) {
      await AppSettings.store.remove(setting.key);
    }
    await init(loadWebConfigFile: loadWebConfigFile);
  }

  static Future<SharedPreferences> init({bool loadWebConfigFile = true}) async {
    if (AppSettings._store != null) return AppSettings.store;

    final store = AppSettings._store = await SharedPreferences.getInstance();

    // Migrate wrong datatype for fontSizeFactor
    final fontSizeFactorString = Result(
      () => store.getString(AppSettings.fontSizeFactor.key),
    ).asValue?.value;
    if (fontSizeFactorString != null) {
      Logs().i('Migrate wrong datatype for fontSizeFactor!');
      await store.remove(AppSettings.fontSizeFactor.key);
      final fontSizeFactor = double.tryParse(fontSizeFactorString);
      if (fontSizeFactor != null) {
        await store.setDouble(AppSettings.fontSizeFactor.key, fontSizeFactor);
      }
    }

    if (store.getBool(AppSettings.sendOnEnter.key) == null) {
      await store.setBool(AppSettings.sendOnEnter.key, !PlatformInfos.isMobile);
    }
    if (store.getBool(AppSettings.doubleTapToReact.key) == null) {
      await store.setBool(
        AppSettings.doubleTapToReact.key,
        PlatformInfos.isMobile,
      );
    }

    // Load configuration from config.json file or MDM:
    if (PlatformInfos.isMobile) {
      _platformConfiguration =
          await ManagedConfigurations().getManagedConfigurations;
    } else if (kIsWeb && loadWebConfigFile) {
      try {
        final configJsonString = utf8.decode(
          (await http.get(Uri.parse('config.json'))).bodyBytes,
        );
        _platformConfiguration =
            json.decode(configJsonString) as Map<String, Object?>;
      } on FormatException catch (_) {
        Logs().v('[ConfigLoader] config.json not found');
      } catch (e) {
        Logs().v('[ConfigLoader] config.json not found', e);
      }
    }

    return store;
  }
}

extension AppSettingsBoolNExtension on AppSettings<bool?> {
  bool? get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsBoolExtension on AppSettings<bool> {
  bool get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(bool value) => AppSettings.store.setBool(key, value);
}

extension AppSettingsStringExtension on AppSettings<String> {
  String get value {
    final value = Result(() => AppSettings.store.getString(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(String value) => AppSettings.store.setString(key, value);
}

extension AppSettingsIntExtension on AppSettings<int> {
  int get value {
    final value = Result(() => AppSettings.store.getInt(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(int value) => AppSettings.store.setInt(key, value);
}

extension AppSettingsDoubleExtension on AppSettings<double> {
  double get value {
    final value = Result(() => AppSettings.store.getDouble(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(double value) => AppSettings.store.setDouble(key, value);
}

extension AppSettingsStringListExtension on AppSettings<List<String>> {
  List<String> get value {
    final value = Result(() => AppSettings.store.getStringList(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(List<String> value) =>
      AppSettings.store.setStringList(key, value);
}
