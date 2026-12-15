// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/adaptive_dialog_action.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// True if [latest] (e.g. a release tag "2.12.0") is a higher x.y.z than
/// [current]. Suffixes like "-lj.1" or "+3580" are ignored, so an equal,
/// older or unparsable release never shows the update banner.
bool isNewerVersion(String latest, String current) {
  List<int>? parse(String v) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(v.trim());
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m[i]!)];
  }

  final a = parse(latest), b = parse(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

abstract class UpdateNotifier {
  static const String versionStoreKey = 'last_known_version';
  static const String dismissedUpdateStoreKey = 'dismissed_update_version';

  /// LJ fork: this platform's file on a GitHub release (no store or package
  /// manager carries LegacyChat). Download opens it in the browser.
  /// Windows gets the installer, named per version
  /// (LegacyChat-Setup-2026.12.2.exe).
  static String? get _assetName => PlatformInfos.isWindows
      ? 'LegacyChat-Setup-*.exe'
      : PlatformInfos.isAndroid
      ? 'LegacyChat-android-arm64.apk'
      : PlatformInfos.isLinux
      ? 'LegacyChat-linux-x64.tar.gz'
      : null;

  /// Checks GitHub for a newer release with this platform's file and
  /// displays a banner with a download link.
  /// [pattern] may hold one `*` (any text, e.g. the version).
  @visibleForTesting
  static bool assetMatches(Object? name, String pattern) {
    if (name is! String) return false;
    final star = pattern.indexOf('*');
    if (star < 0) return name == pattern;
    final head = pattern.substring(0, star);
    final tail = pattern.substring(star + 1);
    return name.length >= head.length + tail.length &&
        name.startsWith(head) &&
        name.endsWith(tail);
  }

  /// Settings shows "Check for updates" only where there's a file to get.
  static bool get canCheck => _assetName != null;

  /// [manual] = the Settings button: skips the daily limit, the auto-check
  /// setting and an earlier "Close", and says so when there's nothing newer.
  static Future<void> showUpdateAvailableBanner(
    BuildContext context, {
    bool manual = false,
  }) async {
    final assetName = _assetName;
    if (assetName == null) return;
    if (!manual && !AppSettings.checkForUpdates.value) return;

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);

    // Check for updates at most once per day
    final today = DateTime.now().toIso8601String().split('T').first;
    if (!manual) {
      if (AppSettings.lastUpdateCheckDate.value == today) return;
      await AppSettings.lastUpdateCheckDate.setItem(today);
    }
    void tell(String text) {
      if (manual) scaffoldMessenger.showSnackBar(SnackBar(content: Text(text)));
    }

    final String latestVersion;
    final String downloadUrl;
    try {
      final response = await http.get(
        Uri.parse(AppConfig.latestReleaseApiUrl),
        headers: {'Accept': 'application/vnd.github+json'},
      );
      if (response.statusCode != 200) {
        tell("Couldn't check for updates (${response.statusCode})");
        return;
      }
      final release = jsonDecode(response.body) as Map<String, Object?>;
      latestVersion = (release['tag_name'] as String).replaceFirst(
        RegExp('^v'),
        '',
      );
      final installer = (release['assets'] as List)
          .cast<Map<String, Object?>>()
          .firstWhere((asset) => assetMatches(asset['name'], assetName));
      downloadUrl = installer['browser_download_url'] as String;
    } catch (e, s) {
      Logs().w('Unable to check for updates', e, s);
      tell("Couldn't check for updates");
      return;
    }

    final currentVersion = await PlatformInfos.getVersion();
    if (!isNewerVersion(latestVersion, currentVersion)) {
      tell("You're up to date ($currentVersion)");
      return;
    }

    final store = await SharedPreferences.getInstance();
    if (!manual && store.getString(dismissedUpdateStoreKey) == latestVersion) {
      return;
    }

    scaffoldMessenger.showMaterialBanner(
      MaterialBanner(
        leading: const Icon(Icons.system_update_outlined),
        content: Text(l10n.updateAvailable(latestVersion)),
        actions: [
          TextButton(
            onPressed: () {
              store.setString(dismissedUpdateStoreKey, latestVersion);
              scaffoldMessenger.hideCurrentMaterialBanner();
            },
            child: Text(l10n.close),
          ),
          TextButton(
            onPressed: () {
              // A full browser, not an in-app tab: Brave's custom tab stalls at 100% on APKs.
              launchUrlString(
                downloadUrl,
                mode: LaunchMode.externalApplication,
              );
              scaffoldMessenger.hideCurrentMaterialBanner();
            },
            child: Text(l10n.download),
          ),
        ],
      ),
    );
  }

  static Future<void> showUpdateDialog(BuildContext context) async {
    final l10n = L10n.of(context);
    final currentVersion = await PlatformInfos.getVersion();
    final store = await SharedPreferences.getInstance();
    final storedVersion = store.getString(versionStoreKey);
    if (!context.mounted) return;

    if (currentVersion != storedVersion) {
      if (storedVersion != null) {
        showDialog(
          barrierDismissible: true,
          context: context,
          builder: (context) => AlertDialog(
            title: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 256),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
                child: Image.asset('assets/logo/mini/banner.png'),
              ),
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 256),
              child: Column(
                mainAxisSize: .min,
                spacing: 16,
                children: [
                  Text(
                    l10n.updateInstalled(currentVersion),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    l10n.possibleByYou,
                    textAlign: .center,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
              ),
            ),
            actions: [
              AdaptiveDialogAction(
                bigButtons: true,
                targetPlatform: TargetPlatform.android,
                onPressed: () => launchUrlString(AppConfig.changelogUrl),
                child: Text(l10n.changelog),
              ),
              AdaptiveDialogAction(
                bigButtons: true,
                targetPlatform: TargetPlatform.android,
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.close),
              ),
            ],
          ),
        );
      }
      await store.setString(versionStoreKey, currentVersion);
    }
  }
}
