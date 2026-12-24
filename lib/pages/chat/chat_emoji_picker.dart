// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/gif_picker.dart';
import 'package:fluffychat/pages/chat/sticker_picker_dialog.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'chat.dart';

class ChatEmojiPicker extends StatelessWidget {
  final ChatController controller;
  const ChatEmojiPicker(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedSize(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      child: controller.showEmojiPicker
          ? SizedBox(
              height: MediaQuery.sizeOf(context).height / 2,
              child: DefaultTabController(
                length: GifPicker.available ? 3 : 2,
                child: Column(
                  children: [
                    TabBar(
                      tabs: [
                        Tab(text: L10n.of(context).emojis),
                        Tab(text: L10n.of(context).stickers),
                        if (GifPicker.available) const Tab(text: 'GIFs'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          // LJ fork: columns follow the width (~44 px per
                          // emoji) instead of a fixed 10, which left huge gaps.
                          LayoutBuilder(
                            builder: (context, constraints) => EmojiPicker(
                              onEmojiSelected: controller.onEmojiSelected,
                              onBackspacePressed:
                                  controller.emojiPickerBackspace,
                              config: Config(
                                locale: Localizations.localeOf(context),
                                emojiViewConfig: EmojiViewConfig(
                                  columns: (constraints.maxWidth / 44)
                                      .floor()
                                      .clamp(7, 40),
                                  recentsLimit: 40,
                                  noRecents: const NoRecent(),
                                  backgroundColor:
                                      theme.colorScheme.onInverseSurface,
                                ),
                                bottomActionBarConfig:
                                    const BottomActionBarConfig(enabled: false),
                                categoryViewConfig: CategoryViewConfig(
                                  backspaceColor: theme.colorScheme.primary,
                                  iconColor: theme.colorScheme.primary
                                      .withAlpha(128),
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
                          StickerPickerDialog(
                            room: controller.room,
                            onSelected: (sticker, _) async {
                              final proceed = await showTrustUserInRoomDialog(
                                context,
                                controller.room,
                              );
                              if (!proceed) return;
                              controller.room.sendEvent(
                                {
                                  'body': sticker.body,
                                  'info': sticker.info ?? {},
                                  'url': sticker.url.toString(),
                                },
                                type: EventTypes.Sticker,
                                threadRootEventId: controller.activeThreadId,
                                threadLastEventId: controller.threadLastEventId,
                              );
                              controller.hideEmojiPicker();
                            },
                          ),
                          if (GifPicker.available)
                            GifPicker(onSelected: controller.sendGif),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class NoRecent extends StatelessWidget {
  const NoRecent({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          L10n.of(context).emoteKeyboardNoRecents,
          style: Theme.of(context).textTheme.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
