// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/settings_notifications/push_rule_extensions.dart';
import 'package:fluffychat/utils/notifications/background_push.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/quick_reply_popup.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/widgets/always_notify_list.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/network_sounds_dialog.dart';
import 'package:fluffychat/widgets/settings_section_header.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:unifiedpush/unifiedpush.dart';
import 'package:unifiedpush_ui/unifiedpush_ui.dart';

import '../../utils/localized_exception_extension.dart';
import '../../widgets/matrix.dart';
import 'settings_notifications.dart';

class SettingsNotificationsView extends StatelessWidget {
  final SettingsNotificationsController controller;

  const SettingsNotificationsView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final pushRules = Matrix.of(context).client.globalPushRules;
    final overrides = [
      ...?pushRules?.override?.where((r) => !r.ruleId.startsWith('!')),
    ];
    final pushCategories = [
      // LJ fork: per-chat mutes are override rules named by room id; they
      // belong to each chat's own notification setting, not this list.
      if (overrides.isNotEmpty) (rules: overrides, kind: PushRuleKind.override),
      if (pushRules?.content?.isNotEmpty ?? false)
        (rules: pushRules?.content ?? [], kind: PushRuleKind.content),
      if (pushRules?.sender?.isNotEmpty ?? false)
        (rules: pushRules?.sender ?? [], kind: PushRuleKind.sender),
      if (pushRules?.underride?.isNotEmpty ?? false)
        (rules: pushRules?.underride ?? [], kind: PushRuleKind.underride),
    ];
    final pushService = Matrix.of(context).backgroundPush;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !FluffyThemes.isColumnMode(context),
        centerTitle: FluffyThemes.isColumnMode(context),
        title: Text(L10n.of(context).notifications),
      ),
      body: MaxWidthBody(
        child: StreamBuilder(
          stream: Matrix.of(context).client.onSync.stream.where(
            (syncUpdate) =>
                syncUpdate.accountData?.any(
                  (accountData) => accountData.type == 'm.push_rules',
                ) ??
                false,
          ),
          builder: (BuildContext context, _) {
            final theme = Theme.of(context);
            final lastReceivedPush =
                lastReceivedPushNotification[Matrix.of(
                  context,
                ).client.clientName];
            return SelectionArea(
              child: Column(
                children: [
                  if (kDebugMode && lastReceivedPush != null)
                    ListTile(
                      title: Text('Last received push notification'),
                      subtitle: Text(lastReceivedPush.toIso8601String()),
                    ),
                  const SettingsSectionHeader.thisDevice('General'),
                  SettingsSwitchListTile.adaptive(
                    title: 'Notifications on this device',
                    subtitle:
                        'Off: this device stays silent. Your other devices still notify.',
                    setting: AppSettings.deviceNotifications,
                  ),
                  Builder(
                    builder: (context) {
                      final from = AppSettings.quietHoursFrom.value;
                      final to = AppSettings.quietHoursTo.value;
                      String hm(int m) => TimeOfDay(
                        hour: m ~/ 60,
                        minute: m % 60,
                      ).format(context);
                      final on = from >= 0 && to >= 0;
                      return ListTile(
                        title: const Text('Quiet hours on this device'),
                        subtitle: Text(
                          on
                              ? '${hm(from)} – ${hm(to)}. Mentions and keyword alerts still come through.'
                              : 'Off',
                        ),
                        onTap: controller.setQuietHours,
                        trailing: on
                            ? IconButton(
                                icon: const Icon(Icons.close),
                                tooltip: 'Turn off',
                                onPressed: controller.clearQuietHours,
                              )
                            : null,
                      );
                    },
                  ),
                  SettingsSwitchListTile.adaptive(
                    title: 'Only pinned chats on this device',
                    subtitle:
                        'Other chats stay silent. Mentions and keyword alerts still come through.',
                    setting: AppSettings.favoritesOnly,
                  ),
                  StatefulBuilder(
                    builder: (context, setState) {
                      const choices = {
                        0: 'Notify for everything',
                        15: 'Skip messages older than 15 minutes',
                        60: 'Skip messages older than 1 hour',
                        360: 'Skip messages older than 6 hours',
                        1440: 'Skip messages older than 1 day',
                      };
                      final now = AppSettings.oldNotifyCutoff.value;
                      return PopupMenuButton<int>(
                        tooltip: '',
                        onSelected: (v) async {
                          await AppSettings.oldNotifyCutoff.setItem(v);
                          setState(() {});
                        },
                        itemBuilder: (_) => [
                          for (final e in choices.entries)
                            CheckedPopupMenuItem(
                              value: e.key,
                              checked: e.key == now,
                              child: Text(e.value),
                            ),
                        ],
                        child: ListTile(
                          title: const Text('Notifications for old messages'),
                          subtitle: Text(
                            '${choices[now] ?? '$now minutes'}. Bridges load '
                            'history as new messages; skipping old ones avoids a '
                            'flood, but a phone offline longer than this gets that '
                            'gap silently.',
                          ),
                        ),
                      );
                    },
                  ),
                  if (PlatformInfos.isAndroid || PlatformInfos.isWindows)
                    ListTile(
                      title: const Text('Sound per network'),
                      subtitle: const Text(
                        'A different notification sound for WhatsApp, SMS, Slack…',
                      ),
                      onTap: () => showNetworkSoundsDialog(
                        context,
                        Matrix.of(context).client,
                      ),
                    ),
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Quick-reply popup',
                      subtitle:
                          'New messages pop up over other apps so you can reply right there. Needs "Display over other apps".',
                      setting: AppSettings.quickReplyPopup,
                      onChanged: (on) {
                        if (on) QuickReplyPopup.ensurePermission();
                      },
                    ),
                  if (kIsWeb)
                    SettingsSwitchListTile.adaptive(
                      title: L10n.of(context).playSoundOnNotification,
                      setting: AppSettings.webNotificationSound,
                    ),
                  if (PlatformInfos.isAndroid) ...[
                    Divider(color: theme.dividerColor),
                    const SettingsSectionHeader.thisDevice('Read aloud'),
                  ],
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Read new messages aloud',
                      subtitle:
                          'Every chat, on this device (e.g. while driving). For single chats: long-press the chat in the list.',
                      setting: AppSettings.autoReadAloud,
                    ),
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Say who sent it',
                      subtitle:
                          'When reading new messages aloud, say the sender first. Off = just the message.',
                      setting: AppSettings.autoReadSender,
                    ),
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Say the chat name',
                      subtitle:
                          'For group chats, add "in <chat name>" after the sender. Off = just the sender\'s name.',
                      setting: AppSettings.autoReadChatName,
                    ),
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Read aloud during Do Not Disturb',
                      subtitle:
                          'Off = new messages are not read aloud while Do Not Disturb is on.',
                      setting: AppSettings.autoReadInDnd,
                    ),
                  if (PlatformInfos.isAndroid)
                    SettingsSwitchListTile.adaptive(
                      title: 'Only with headphones connected',
                      subtitle:
                          'Never out loud on the phone\'s speaker. Hearing aids, earbuds, car and Bluetooth speakers count as headphones.',
                      setting: AppSettings.autoReadHeadphones,
                    ),
                  if (PlatformInfos.isAndroid)
                    StatefulBuilder(
                      builder: (context, setState) => ListTile(
                        title: const Text('Pause read aloud'),
                        subtitle: Text(switch (ReadAloud.pausedLabel) {
                          final label? =>
                            '${label[0].toUpperCase()}${label.substring(1)}. Tap to resume.',
                          null =>
                            'For an hour, until tomorrow, or a time you pick. Also in your profile picture menu.',
                        }),
                        onTap: () async {
                          await ReadAloud.togglePause(context);
                          if (context.mounted) setState(() {});
                        },
                      ),
                    ),
                  Divider(color: theme.dividerColor),
                  const SettingsSectionHeader.allDevices('People and keywords'),
                  AlwaysNotifyTile(Matrix.of(context).client),
                  ListTile(
                    title: const Text('Add keyword alert'),
                    subtitle: const Text(
                      'Keywords are listed below; use More on one to remove it.',
                    ),
                    onTap: controller.isLoading
                        ? null
                        : controller.addKeywordAlert,
                  ),
                  if (pushRules != null)
                    for (final category in pushCategories) ...[
                      SettingsSectionHeader.allDevices(
                        category.kind.localized(L10n.of(context)),
                      ),
                      for (final rule in category.rules)
                        ListTile(
                          title: Text(rule.getPushRuleName(L10n.of(context))),
                          subtitle: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: rule.getPushRuleDescription(
                                    L10n.of(context),
                                  ),
                                ),
                                const TextSpan(text: ' '),
                                WidgetSpan(
                                  child: InkWell(
                                    onTap: () => controller.editPushRule(
                                      rule,
                                      category.kind,
                                    ),
                                    child: Text(
                                      L10n.of(context).more,
                                      style: TextStyle(
                                        color: theme.colorScheme.primary,
                                        decoration: TextDecoration.underline,
                                        decorationColor:
                                            theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          trailing: Switch.adaptive(
                            value: rule.notifySwitchValue,
                            onChanged: controller.isLoading
                                ? null
                                : rule.ruleId != '.m.rule.master' &&
                                      Matrix.of(
                                        context,
                                      ).client.allPushNotificationsMuted
                                ? null
                                : (_) => controller.togglePushRule(
                                    category.kind,
                                    rule,
                                  ),
                          ),
                        ),
                      Divider(color: theme.dividerColor),
                    ],

                  if (PlatformInfos.isMobile &&
                      pushService?.firebaseEnabled != true)
                    ListTile(
                      title: Text(L10n.of(context).buildDoesNotSupportFirebase),
                      leading: Icon(
                        Icons.close,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  if (PlatformInfos.isAndroid)
                    FutureBuilder(
                      future: UnifiedPush.getDistributors(),
                      builder: (context, snapshot) {
                        final distributors = snapshot.data;
                        if (distributors == null || distributors.isEmpty) {
                          if (pushService?.firebaseEnabled == true &&
                              pushService?.fcmToken == null) {
                            return ListTile(
                              title: Text(
                                L10n.of(
                                  context,
                                ).unableToRegisterDeviceForFirebase,
                              ),
                              leading: Icon(
                                Icons.close,
                                color: theme.colorScheme.error,
                              ),
                            );
                          }
                          return SizedBox.shrink();
                        }
                        return ListTile(
                          title: Text(L10n.of(context).unifiedPushDistributors),
                          leading: Icon(Icons.info_outlined),
                          subtitle: SelectableText(distributors.join(', ')),
                          trailing: distributors.length >= 2
                              ? IconButton(
                                  onPressed: () => UnifiedPushUi(
                                    context: context,
                                    instances: ['default'],
                                    unifiedPushFunctions: UPFunctions(),
                                    showNoDistribDialog: false,
                                    onNoDistribDialogDismissed:
                                        () {}, // TODO: Implement me
                                  ).onManyDistributorFound(distributors),
                                  icon: Icon(Icons.edit_outlined),
                                  style: IconButton.styleFrom(
                                    backgroundColor:
                                        theme.colorScheme.primaryContainer,
                                    foregroundColor:
                                        theme.colorScheme.onPrimaryContainer,
                                  ),
                                )
                              : null,
                        );
                      },
                    ),
                  ListTile(
                    title: Text(
                      L10n.of(context).devices,
                      style: TextStyle(
                        color: theme.colorScheme.secondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  FutureBuilder<List<Pusher>?>(
                    future: controller.pusherFuture ??= Matrix.of(
                      context,
                    ).client.getPushers(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            snapshot.error!.toLocalizedString(context),
                          ),
                        );
                      }
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        );
                      }
                      final pushers = snapshot.data ?? [];
                      if (pushers.isEmpty) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16.0),
                            child: Text(L10n.of(context).noOtherDevicesFound),
                          ),
                        );
                      }
                      return SelectionArea(
                        child: ListView.builder(
                          physics: const NeverScrollableScrollPhysics(),
                          shrinkWrap: true,
                          itemCount: pushers.length,
                          itemBuilder: (_, i) => ListTile(
                            title: Text(pushers[i].appId),
                            subtitle: Text(pushers[i].data.url.toString()),
                            onTap: () => controller.onPusherTap(pushers[i]),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
