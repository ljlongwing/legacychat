// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/gif_picker.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/mcp_server.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/private_search/private_search.dart';
import 'package:fluffychat/utils/snippets.dart';
import 'package:fluffychat/utils/windows_autostart.dart'
    if (dart.library.js_interop) 'package:fluffychat/utils/web_stubs.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/settings_switch_list_tile.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_chat.dart';

class SettingsChatView extends StatelessWidget {
  final SettingsChatController controller;
  const SettingsChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(L10n.of(context).chat),
        automaticallyImplyLeading: !FluffyThemes.isColumnMode(context),
        centerTitle: FluffyThemes.isColumnMode(context),
      ),
      body: ListTileTheme(
        iconColor: theme.textTheme.bodyLarge!.color,
        child: MaxWidthBody(
          child: Column(
            children: [
              if (PlatformInfos.isWindows)
                StatefulBuilder(
                  builder: (context, setState) {
                    final enabled = WindowsAutostart.enabled;
                    final minimized = WindowsAutostart.minimized;
                    void apply({required bool on, required bool min}) {
                      try {
                        WindowsAutostart.set(enabled: on, minimized: min);
                      } catch (e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Windows did not allow changing the startup setting: $e',
                            ),
                          ),
                        );
                      }
                      setState(() {});
                    }

                    return Column(
                      children: [
                        SwitchListTile.adaptive(
                          title: const Text('Start with Windows'),
                          subtitle: const Text(
                            'Opens LegacyChat when you sign in to Windows',
                          ),
                          value: enabled,
                          onChanged: (on) => apply(on: on, min: minimized),
                        ),
                        SwitchListTile.adaptive(
                          title: const Text('Start minimized'),
                          subtitle: const Text(
                            'At sign-in, go straight to the tray',
                          ),
                          value: enabled && minimized,
                          onChanged: enabled
                              ? (on) => apply(on: true, min: on)
                              : null,
                        ),
                      ],
                    );
                  },
                ),
              StatefulBuilder(
                builder: (context, setState) {
                  final own = AppSettings.klipyApiKey.value.trim().isNotEmpty;
                  return ListTile(
                    leading: const Icon(Icons.gif_box_outlined),
                    title: const Text('GIF search key (KLIPY)'),
                    subtitle: Text(
                      own
                          ? 'Using your own key'
                          : GifPicker.hasProxy
                          ? 'Using your server. Tap to use your own key.'
                          : 'Not set. Get a free key at partner.klipy.com',
                    ),
                    onTap: () async {
                      final key = await showTextInputDialog(
                        context: context,
                        title: 'KLIPY API key',
                        message:
                            '1. Sign up at klipy.com/join\n'
                            '2. Open partner.klipy.com and click Add Platform\n'
                            '3. Under API Keys, copy your key and paste it here\n\n'
                            'Leave empty to use your server (if it offers GIF search).',
                        initialText: AppSettings.klipyApiKey.value,
                        autocorrect: false,
                      );
                      if (key == null) return;
                      await AppSettings.klipyApiKey.setItem(key.trim());
                      setState(() {});
                    },
                  );
                },
              ),
              if (PlatformInfos.isMobile)
                SettingsSwitchListTile.adaptive(
                  title: 'Stay up to date in the background',
                  subtitle:
                      'The chat list is current the moment you open the app. Uses a little more battery and data.',
                  setting: AppSettings.syncInBackground,
                ),
              if (LocalSms.supported)
                SettingsSwitchListTile.adaptive(
                  title: 'Offline texts',
                  subtitle:
                      'With no data, show and send texts straight from this phone',
                  setting: AppSettings.offlineSms,
                  onChanged: (on) async {
                    if (!on || await LocalSms.hasPermissions()) return;
                    await LocalSms.requestPermissions();
                  },
                ),
              SettingsSwitchListTile.adaptive(
                title: 'Show unread message counts',
                subtitle:
                    'Off: unread chats are bold with a dot; mentions still show a red count',
                setting: AppSettings.showUnreadCounts,
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Security codes folder',
                subtitle:
                    'Verification-code texts (bank, PayPal…) share one row in the chat list',
                setting: AppSettings.codesFolder,
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Reaction animations',
                subtitle: 'A new reaction pops on its message',
                setting: AppSettings.reactionAnimations,
              ),
              ListTile(
                leading: const Icon(Icons.short_text_outlined),
                title: const Text('Snippets'),
                subtitle: const Text(
                  'Saved replies: type ;name and a space in any chat',
                ),
                onTap: () =>
                    showSnippetsDialog(context, Matrix.of(context).client),
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Hide codes after a day',
                subtitle:
                    'Code texts older than 24 hours leave the chat list until the next code. Search still finds them.',
                setting: AppSettings.hideOldCodes,
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Unknown senders folder',
                subtitle:
                    'Chats from numbers not in your contacts share one row until you reply',
                setting: AppSettings.unknownFolder,
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Promotions folder',
                subtitle:
                    'Texts from short codes that aren\'t security codes (store sales, alerts) share one row',
                setting: AppSettings.promotionsFolder,
              ),
              // LJ fork options (lib/utils/legacy_options.dart).
              ListTile(
                title: Text(
                  'LegacyChat',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.secondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ValueListenableBuilder<String>(
                valueListenable: PrivateSearch.of(
                  Matrix.of(context).client,
                ).status,
                builder: (context, status, _) => ListTile(
                  leading: const Icon(Icons.manage_search_outlined),
                  title: const Text('Private message search'),
                  subtitle: Text(
                    '$status\nYour devices index messages; the server only '
                    'stores scrambled tokens and can\'t read your messages.',
                  ),
                ),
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
                      leading: const Icon(Icons.history_toggle_off_outlined),
                      title: const Text('Notifications for old messages'),
                      subtitle: Text(
                        '${choices[now] ?? '$now minutes'}. Bridges load '
                        'history as new messages; skipping old ones avoids a '
                        'flood, but a phone offline longer than this gets that '
                        'gap silently. This device only.',
                      ),
                    ),
                  );
                },
              ),
              StatefulBuilder(
                builder: (context, setState) {
                  const choices = {
                    'auto':
                        'Automatic: only on a server running the LegacyChat add-ons',
                    'on': 'Always',
                    'off': 'Never',
                  };
                  final now = AppSettings.serverCopies.value;
                  return PopupMenuButton<String>(
                    tooltip: '',
                    onSelected: (v) async {
                      await AppSettings.serverCopies.setItem(v);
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
                      leading: const Icon(Icons.cloud_outlined),
                      title: const Text(
                        'Keep drafts, saved text and notes on the server',
                      ),
                      subtitle: Text(
                        '${choices[now] ?? now}. They sync between devices but '
                        'are stored unencrypted, so the server admin could read '
                        'them, including text from encrypted chats. This device only.',
                      ),
                    ),
                  );
                },
              ),
              if (PlatformInfos.isDesktop)
                StatefulBuilder(
                  builder: (context, setState) {
                    final on = AppSettings.mcpServer.value;
                    return Column(
                      children: [
                        SwitchListTile.adaptive(
                          secondary: const Icon(Icons.smart_toy_outlined),
                          title: const Text('AI assistant access (MCP)'),
                          subtitle: const Text(
                            'Lets AI apps on this computer (Claude and others) '
                            'list, read and search your chats through '
                            'LegacyChat. Only this computer can connect, with '
                            'a private key. Reading never marks anything read.',
                          ),
                          value: on,
                          onChanged: (v) async {
                            final client = Matrix.of(context).client;
                            await AppSettings.mcpServer.setItem(v);
                            await LegacyMcp.apply(client);
                            setState(() {});
                          },
                        ),
                        if (on) ...[
                          SwitchListTile.adaptive(
                            secondary: const Icon(Icons.send_outlined),
                            title: const Text(
                              'Let AI assistants send messages',
                            ),
                            subtitle: const Text(
                              'Off: they can read but not send.',
                            ),
                            value: AppSettings.mcpAllowSend.value,
                            onChanged: (v) async {
                              await AppSettings.mcpAllowSend.setItem(v);
                              setState(() {});
                            },
                          ),
                          ListTile(
                            leading: const Icon(Icons.copy_outlined),
                            title: const Text('Copy setup command'),
                            subtitle: Text(
                              'For Claude Code. Other apps: URL '
                              '${LegacyMcp.url} with header '
                              '"Authorization: Bearer <key>". Contains your '
                              'key: do not share it.',
                            ),
                            onTap: () {
                              Clipboard.setData(
                                ClipboardData(text: LegacyMcp.setupCommand),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Copied')),
                              );
                            },
                          ),
                        ],
                      ],
                    );
                  },
                ),
              if (PlatformInfos.isWindows)
                StatefulBuilder(
                  builder: (context, setState) => SwitchListTile.adaptive(
                    secondary: const Icon(Icons.close_outlined),
                    title: const Text('Close button hides to tray'),
                    subtitle: const Text(
                      'Off: closing the window quits LegacyChat',
                    ),
                    value: WindowsCloseToTray.value,
                    onChanged: (v) {
                      WindowsCloseToTray.set(v);
                      setState(() {});
                    },
                  ),
                ),
              SettingsSwitchListTile.adaptive(
                title: 'Link previews',
                subtitle:
                    'Cards under messages with links. Your server fetches each link to build them.',
                setting: AppSettings.linkPreviews,
              ),
              SettingsSwitchListTile.adaptive(
                title: 'Trust bridge bots automatically',
                subtitle:
                    'Skip the key check for your own server\'s bridge bots (…bot accounts). Off: confirm them like anyone else.',
                setting: AppSettings.trustBridgeBots,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).formattedMessages,
                subtitle: L10n.of(context).formattedMessagesDescription,
                setting: AppSettings.renderHtml,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideRedactedMessages,
                subtitle: L10n.of(context).hideRedactedMessagesBody,
                setting: AppSettings.hideRedactedEvents,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideRoomsInSpaces,
                setting: AppSettings.hideRoomsInSpaces,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).hideInvalidOrUnknownMessageFormats,
                setting: AppSettings.hideUnknownEvents,
              ),
              if (PlatformInfos.isMobile)
                SettingsSwitchListTile.adaptive(
                  title: L10n.of(context).autoplayImages,
                  setting: AppSettings.autoplayImages,
                ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).sendOnEnter,
                setting: AppSettings.sendOnEnter,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).swipeRightToLeftToReply,
                setting: AppSettings.swipeRightToLeftToReply,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).showThumbnailsInTimeline,
                setting: AppSettings.showThumbnailsInTimeline,
              ),
              SettingsSwitchListTile.adaptive(
                title: L10n.of(context).doubleTapToReact,
                subtitle: L10n.of(context).doubleTapToReactDescription,
                setting: AppSettings.doubleTapToReact,
                onChanged: (_) => controller.updateState(),
              ),
              if (AppSettings.doubleTapToReact.value)
                ListTile(
                  title: Text(L10n.of(context).doubleTapReaction),
                  trailing: Text(
                    AppSettings.doubleTapReaction.value,
                    style: const TextStyle(fontSize: 24),
                  ),
                  onTap: () async {
                    final emoji = await showAdaptiveBottomSheet<String>(
                      context: context,
                      builder: (context) => Scaffold(
                        appBar: AppBar(
                          title: Text(L10n.of(context).doubleTapReaction),
                          leading: CloseButton(
                            onPressed: () => Navigator.of(context).pop(null),
                          ),
                        ),
                        body: SizedBox(
                          height: double.infinity,
                          child: EmojiPicker(
                            onEmojiSelected: (_, emoji) =>
                                Navigator.of(context).pop(emoji.emoji),
                            config: Config(
                              locale: Localizations.localeOf(context),
                              emojiViewConfig: const EmojiViewConfig(
                                backgroundColor: Colors.transparent,
                              ),
                              bottomActionBarConfig:
                                  const BottomActionBarConfig(enabled: false),
                              categoryViewConfig: CategoryViewConfig(
                                initCategory: Category.SMILEYS,
                                backspaceColor: theme.colorScheme.primary,
                                iconColor: theme.colorScheme.primary.withAlpha(
                                  128,
                                ),
                                iconColorSelected: theme.colorScheme.primary,
                                indicatorColor: theme.colorScheme.primary,
                                backgroundColor: theme.colorScheme.surface,
                              ),
                              skinToneConfig: SkinToneConfig(
                                dialogBackgroundColor: Color.lerp(
                                  theme.colorScheme.surface,
                                  theme.colorScheme.primaryContainer,
                                  0.75,
                                )!,
                                indicatorColor: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                    if (emoji != null) {
                      await AppSettings.doubleTapReaction.setItem(emoji);
                      controller.updateState();
                    }
                  },
                ),
              Divider(color: theme.dividerColor),
              ListTile(
                title: Text(
                  L10n.of(context).customEmojisAndStickers,
                  style: TextStyle(
                    color: theme.colorScheme.secondary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ListTile(
                title: Text(L10n.of(context).customEmojisAndStickers),
                subtitle: Text(L10n.of(context).customEmojisAndStickersBody),
                onTap: () => context.go('/rooms/settings/chat/emotes'),
                trailing: const Padding(
                  padding: EdgeInsets.all(16.0),
                  child: Icon(Icons.chevron_right_outlined),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
