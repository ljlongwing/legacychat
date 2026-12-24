// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:material_ui/material_ui.dart';

// LJ fork: draggable divider. Shared so every route's layout uses one width.
final ValueNotifier<double> _listWidth = ValueNotifier(
  AppSettings.chatListWidth.value,
);

class TwoColumnLayout extends StatelessWidget {
  final Widget mainView;
  final Widget sideView;
  final bool hasNavigationRail;

  const TwoColumnLayout({
    super.key,
    required this.mainView,
    required this.sideView,
    this.hasNavigationRail = true,
  });
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ScaffoldMessenger(
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => ValueListenableBuilder(
            valueListenable: _listWidth,
            builder: (context, listWidth, _) {
              // Keep at least 400 px for the chat itself.
              final maxWidth =
                  (constraints.maxWidth -
                          400 -
                          (hasNavigationRail ? FluffyThemes.railWidth : 0))
                      .clamp(260.0, double.infinity);
              final width = listWidth.clamp(260.0, maxWidth);
              return Row(
                children: [
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: const BoxDecoration(),
                    width:
                        width +
                        (hasNavigationRail ? FluffyThemes.railWidth : 0),
                    // AppBar and ListTile apply horizontal SafeArea internally.
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: true,
                      removeRight: true,
                      child: mainView,
                    ),
                  ),
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeColumn,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onHorizontalDragUpdate: (d) => _listWidth.value =
                          (width + d.delta.dx).clamp(260.0, maxWidth),
                      onHorizontalDragEnd: (_) =>
                          AppSettings.chatListWidth.setItem(_listWidth.value),
                      onDoubleTap: () {
                        _listWidth.value = FluffyThemes.columnWidth;
                        AppSettings.chatListWidth.setItem(_listWidth.value);
                      },
                      child: SizedBox(
                        width: 7,
                        child: Center(
                          child: Container(
                            width: 1.0,
                            color: theme.dividerColor,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: ClipRRect(child: sideView)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
