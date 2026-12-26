// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/chat_list/chat_list.dart';
import 'package:fluffychat/pages/chat_list/client_chooser_button.dart';
import 'package:fluffychat/pages/chat_list/navigation_rail.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_list_body.dart';

class ChatListView extends StatelessWidget {
  final ChatListController controller;

  const ChatListView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final oneColumnSpacesMode =
        !FluffyThemes.isColumnMode(context) &&
        AppSettings.displayNavigationRail.value;
    return PopScope(
      canPop:
          !controller.isSearchMode &&
          !controller.showRecentSearches &&
          controller.activeSpaceId == null,
      onPopInvokedWithResult: (pop, _) {
        if (pop) return;
        if (controller.activeSpaceId != null) {
          controller.clearActiveSpace();
          return;
        }
        // Also when the recent searches were just cleared: this lets Back work again.
        controller.cancelSearch();
      },
      child: Row(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surface,
            child: AnimatedSize(
              duration: FluffyThemes.animationDuration,
              curve: FluffyThemes.animationCurve,
              child:
                  // Desktop and phone each have their own show/hide setting.
                  (FluffyThemes.isColumnMode(context)
                      ? !AppSettings.hideDesktopNavigationRail.value
                      : AppSettings.displayNavigationRail.value)
                  ? SpacesNavigationRail(
                      activeSpaceId: controller.activeSpaceId,
                      onGoToChats: controller.goToChats,
                      onGoToSpaceId: controller.setActiveSpace,
                      activeFilter: controller.activeFilter,
                      onGoToFilter: controller.goToFilter,
                      footer: ClientChooserButton(controller),
                    )
                  : SizedBox(
                      width: 0,
                      height: MediaQuery.sizeOf(context).height,
                    ),
            ),
          ),
          if (FluffyThemes.isColumnMode(context) &&
              !AppSettings.hideDesktopNavigationRail.value)
            Container(width: 1, color: Theme.of(context).dividerColor),

          Expanded(
            child: GestureDetector(
              onTap: FocusManager.instance.primaryFocus?.unfocus,
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              child: Scaffold(
                backgroundColor: oneColumnSpacesMode
                    ? Theme.of(context).colorScheme.surfaceContainer
                    : null,
                body: SafeArea(
                  top: oneColumnSpacesMode,
                  bottom: false,
                  left: false,
                  right: false,
                  child: Material(
                    clipBehavior: oneColumnSpacesMode
                        ? Clip.hardEdge
                        : Clip.none,
                    borderRadius: oneColumnSpacesMode
                        ? BorderRadius.only(
                            topLeft: Radius.circular(AppConfig.borderRadius),
                          )
                        : null,
                    color: oneColumnSpacesMode
                        ? Theme.of(context).colorScheme.surface
                        : null,
                    // The navigation rail already sits at the left edge.
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: oneColumnSpacesMode,
                      removeLeft: oneColumnSpacesMode,
                      child: ChatListViewBody(controller),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
