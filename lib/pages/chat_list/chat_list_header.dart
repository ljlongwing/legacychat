// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/utils/folded_tags.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/utils/sync_status_localization.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/matrix.dart';
import '../../widgets/status_badge.dart';

class ChatListHeader extends StatelessWidget implements PreferredSizeWidget {
  final ChatListController controller;
  final bool globalSearch;

  const ChatListHeader({
    super.key,
    required this.controller,
    this.globalSearch = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    final isColumnMode = FluffyThemes.isColumnMode(context);

    return SliverAppBar(
      floating: true,
      toolbarHeight: 52,
      pinned: isColumnMode,
      scrolledUnderElevation: 0,
      shape: isColumnMode
          ? Border(bottom: BorderSide(color: theme.dividerColor, width: 1))
          : null,
      backgroundColor: isColumnMode
          ? theme.colorScheme.surface.withAlpha(240)
          : Colors.transparent,
      automaticallyImplyLeading: false,
      title: StreamBuilder(
        stream: client.onSyncStatus.stream,
        builder: (context, snapshot) {
          final status =
              client.onSyncStatus.value ??
              const SyncStatusUpdate(SyncStatus.waitingForResponse);
          final hide =
              client.onSync.value != null &&
              status.status != SyncStatus.error &&
              client.prevBatch != null;
          final search = TextField(
            controller: controller.searchController,
            focusNode: controller.searchFocusNode,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => controller.openFirstSearchMatch(),
            onChanged: (text) =>
                controller.onSearchEnter(text, globalSearch: globalSearch),
            style: const TextStyle(fontSize: 14),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 36,
              ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 36,
                minHeight: 36,
              ),
              filled: false, // LJ: no grey pill, just icon + hint
              border: OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.circular(99),
              ),
              hintText: hide
                  ? L10n.of(context).search
                  : status.calcLocalizedString(context),
              hintStyle: TextStyle(
                fontSize: 14,
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.normal,
              ),

              prefixIcon: hide
                  ? controller.isSearchMode
                        ? IconButton(
                            tooltip: L10n.of(context).cancel,
                            icon: const Icon(Icons.close_outlined),
                            onPressed: controller.cancelSearch,
                            color: theme.colorScheme.onPrimaryContainer,
                          )
                        // LJ fork: the rail (and the account picture in it) is
                        // always there, with this button to show or hide it.
                        : IconButton(
                            tooltip: L10n.of(context).displayNavigationRail,
                            onPressed: controller.openNavrail,
                            icon: StatusBadge(
                              // Only while the rail (and its badges) is hidden.
                              enabled: isColumnMode
                                  ? AppSettings.hideDesktopNavigationRail.value
                                  : !AppSettings.displayNavigationRail.value,
                              // Desktop: a "sidebar" panel icon (panel on the
                              // left); phones keep the usual menu icon.
                              child: isColumnMode
                                  ? Transform.flip(
                                      flipX: true,
                                      child: Icon(
                                        Icons.view_sidebar_outlined,
                                        color: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                      ),
                                    )
                                  : Icon(
                                      Icons.menu,
                                      color:
                                          theme.colorScheme.onPrimaryContainer,
                                    ),
                            ),
                          )
                  : SizedBox(
                      width: 8,
                      height: 8,
                      child: Center(
                        child: CircularProgressIndicator.adaptive(
                          strokeWidth: 2,
                          value: status.progress,
                        ),
                      ),
                    ),
              suffixIcon: controller.isSearchMode && globalSearch
                  ? controller.isSearching
                        ? const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: 10.0,
                              horizontal: 12,
                            ),
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator.adaptive(
                                strokeWidth: 2,
                              ),
                            ),
                          )
                        : TextButton.icon(
                            onPressed: controller.setServer,
                            style: TextButton.styleFrom(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(99),
                              ),
                              textStyle: const TextStyle(fontSize: 12),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: Text(
                              controller.searchServer ??
                                  Matrix.of(context).client.homeserver!.host,
                              maxLines: 2,
                            ),
                          )
                  : null,
            ),
          );
          // Same tree in and out of search mode, or the field is rebuilt and
          // loses focus after the first typed letter.
          return Row(
            children: [
              Expanded(child: search),
              if (client.rooms.isNotEmpty && !controller.isSearchMode) ...[
                const SizedBox(width: 8),
                _ChatFilterPill(controller),
              ],
              if (!controller.isSearchMode)
                PopupMenuButton<String>(
                  tooltip: L10n.of(context).newChat,
                  iconSize: 20,
                  iconColor: theme.colorScheme.onSurfaceVariant,
                  icon: const Icon(Icons.rate_review_outlined),
                  onSelected: (value) => value == _blast
                      ? _messageSeveralChats(context)
                      : context.go(value),
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: '/rooms/newprivatechat',
                      child: ListTile(
                        leading: const Icon(Icons.person_add_outlined),
                        title: Text(L10n.of(context).newChat),
                      ),
                    ),
                    PopupMenuItem(
                      value: '/rooms/newgroup',
                      child: ListTile(
                        leading: const Icon(Icons.group_add_outlined),
                        title: Text(L10n.of(context).createGroup),
                      ),
                    ),
                    const PopupMenuItem(
                      value: _blast,
                      child: ListTile(
                        leading: Icon(Icons.campaign_outlined),
                        title: Text('Message several chats'),
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(56);
}

const _blast = 'blast';

/// LJ fork: type one message, then pick the chats to send it to.
Future<void> _messageSeveralChats(BuildContext context) async {
  final text = await showTextInputDialog(
    context: context,
    title: 'Message several chats',
    message: 'Next, pick the chats. Each gets its own copy.',
    okLabel: 'Pick chats',
    cancelLabel: L10n.of(context).cancel,
    minLines: 3,
    maxLines: 8,
  );
  if (text == null || text.trim().isEmpty || !context.mounted) return;
  await showScaffoldDialog(
    context: context,
    builder: (context) => ShareScaffoldDialog(items: [TextShareItem(text)]),
  );
}

/// One pill showing the current chat filter; tap for a menu of all filters.
class _ChatFilterPill extends StatelessWidget {
  final ChatListController controller;
  const _ChatFilterPill(this.controller);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filters = [
      ActiveFilter.allChats,
      ActiveFilter.unread,
      ActiveFilter.waitingOnMe,
      ActiveFilter.groups,
      ActiveFilter.messages,
    ];
    final current = controller.activeFilter == ActiveFilter.tag
        ? controller.activeTag!.replaceFirst('u.', '')
        : controller.activeFilter.toLocalizedString(context);
    return PopupMenuButton<(ActiveFilter, String?)>(
      tooltip: '',
      onSelected: (v) => controller.setActiveFilter(v.$1, v.$2),
      itemBuilder: (context) => [
        for (final f in filters)
          CheckedPopupMenuItem(
            value: (f, null),
            checked: controller.activeFilter == f,
            child: Text(f.toLocalizedString(context)),
          ),
        for (final tag in controller.roomTags.keys)
          CheckedPopupMenuItem(
            value: (ActiveFilter.tag, tag),
            checked:
                controller.activeFilter == ActiveFilter.tag &&
                controller.activeTag == tag,
            child: Row(
              children: [
                Expanded(child: Text(tag.replaceFirst('u.', ''))),
                // LJ fork: fold this tag into one row in All chats.
                Builder(
                  builder: (context) {
                    final client = Matrix.of(context).client;
                    final folded = client.foldedTags.contains(tag);
                    return IconButton(
                      tooltip: folded
                          ? 'Show these chats in All chats'
                          : 'Collapse into one row in All chats',
                      icon: Icon(folded ? Icons.folder : Icons.folder_outlined),
                      onPressed: () {
                        Navigator.of(context).pop();
                        client.setTagFolded(tag, !folded);
                      },
                    );
                  },
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              current,
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Icon(
              Icons.arrow_drop_down,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}
