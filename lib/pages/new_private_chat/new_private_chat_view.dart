// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/pages/new_private_chat/new_private_chat.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import '../../widgets/qr_code_viewer.dart';

class NewPrivateChatView extends StatelessWidget {
  final NewPrivateChatController controller;

  const NewPrivateChatView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final searchResponse = controller.searchResponse;
    final userId = Matrix.of(context).client.userID!;
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        leading: const Center(child: BackButton()),
        title: Text(L10n.of(context).newChat),
        backgroundColor: theme.scaffoldBackgroundColor,
      ),
      body: MaxWidthBody(
        withScrolling: false,
        innerPadding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 8.0,
              ),
              child: TextField(
                autofocus: true,
                focusNode: controller.textFieldFocus,
                controller: controller.controller,
                onChanged: controller.searchUsers,
                decoration: InputDecoration(
                  hintText: 'Name, phone number or username',
                  filled: true,
                  fillColor: theme.colorScheme.secondaryContainer,
                  border: OutlineInputBorder(
                    borderSide: BorderSide.none,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  hintStyle: TextStyle(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.normal,
                  ),
                  prefixIcon: searchResponse == null
                      ? const Icon(Icons.search_outlined)
                      : FutureBuilder(
                          future: searchResponse,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState !=
                                ConnectionState.done) {
                              return const Padding(
                                padding: EdgeInsets.all(10.0),
                                child: SizedBox.square(
                                  dimension: 24,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 1,
                                  ),
                                ),
                              );
                            }
                            return const Icon(Icons.search_outlined);
                          },
                        ),
                  suffixIcon: controller.controller.text.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_outlined),
                          onPressed: () {
                            controller.controller.clear();
                            controller.searchUsers();
                          },
                        ),
                ),
              ),
            ),
            _NetworkChips(controller),
            Expanded(
              child: AnimatedSwitcher(
                duration: FluffyThemes.animationDuration,
                child: searchResponse == null
                    ? ListView(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18.0,
                            ),
                            child: SelectableText.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: L10n.of(context).yourGlobalUserIdIs,
                                  ),
                                  TextSpan(
                                    text: Matrix.of(context).client.userID,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                color: theme.colorScheme.onSurface,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onSecondaryContainer,
                              child: Icon(Icons.adaptive.share_outlined),
                            ),
                            title: Text(L10n.of(context).shareInviteLink),
                            onTap: controller.inviteAction,
                          ),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.tertiaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onTertiaryContainer,
                              child: const Icon(Icons.group_add_outlined),
                            ),
                            title: Text(L10n.of(context).createGroup),
                            onTap: () => context.go('/rooms/newgroup'),
                          ),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onPrimaryContainer,
                              child: const Icon(Icons.workspaces_outlined),
                            ),
                            title: Text(L10n.of(context).createNewSpace),
                            onTap: () => context.go('/rooms/newspace'),
                          ),
                          if (PlatformInfos.isMobile)
                            ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                    theme.colorScheme.primaryFixedDim,
                                foregroundColor:
                                    theme.colorScheme.onPrimaryFixed,
                                child: const Icon(
                                  Icons.qr_code_scanner_outlined,
                                ),
                              ),
                              title: Text(L10n.of(context).scanQrCode),
                              onTap: controller.openScannerAction,
                            ),
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 64.0,
                                vertical: 24.0,
                              ),
                              child: Material(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppConfig.borderRadius,
                                  ),
                                  side: BorderSide(
                                    width: 3,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                color: Colors.transparent,
                                clipBehavior: Clip.hardEdge,
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(
                                    AppConfig.borderRadius,
                                  ),
                                  onTap: () =>
                                      showQrCodeViewer(context, userId),
                                  child: Padding(
                                    padding: const EdgeInsets.all(16.0),
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 200,
                                      ),
                                      child: PrettyQrView.data(
                                        data: 'https://matrix.to/#/$userId',
                                        decoration: PrettyQrDecoration(
                                          shape: PrettyQrSmoothSymbol(
                                            roundFactor: 1,
                                            color: theme.colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : _Results(controller),
              ),
            ),
            if (controller.groupMode) _GroupBar(controller),
          ],
        ),
      ),
    );
  }
}

/// All · Matrix · each connected network, as a dropdown (chips ran off
/// narrow screens).
class _NetworkChips extends StatelessWidget {
  final NewPrivateChatController controller;
  const _NetworkChips(this.controller);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: controller.networks,
      builder: (context, snapshot) {
        final networks = snapshot.data ?? const <ChatNetwork>[];
        if (networks.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const Text('Search on'),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButton<String?>(
                  isExpanded: true,
                  value: controller.network,
                  onChanged: controller.selectNetwork,
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All networks'),
                    ),
                    const DropdownMenuItem(value: '', child: Text('Matrix')),
                    for (final n in networks)
                      DropdownMenuItem(value: n.api.name, child: Text(n.label)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                isSelected: controller.groupMode,
                tooltip: 'Group message',
                icon: const Icon(Icons.group_add_outlined),
                selectedIcon: const Icon(Icons.group_add),
                onPressed: controller.toggleGroupMode,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Results extends StatelessWidget {
  final NewPrivateChatController controller;
  const _Results(this.controller);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder(
      key: ValueKey(controller.searchResponse),
      future: Future.wait([
        controller.searchResponse ?? Future.value(const <Profile>[]),
        controller.networkHits ?? Future.value(const <NetworkHit>[]),
      ]),
      builder: (context, snapshot) {
        final error = snapshot.error;
        if (error != null) {
          return Column(
            mainAxisAlignment: .center,
            children: [
              Text(
                error.toLocalizedString(context),
                textAlign: TextAlign.center,
                style: TextStyle(color: theme.colorScheme.error),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: controller.searchUsers,
                icon: const Icon(Icons.refresh_outlined),
                label: Text(L10n.of(context).tryAgain),
              ),
            ],
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        final profiles = data[0] as List<Profile>;
        final hits = data[1] as List<NetworkHit>;
        if (profiles.isEmpty && hits.isEmpty) {
          return Column(
            mainAxisAlignment: .center,
            children: [
              const Icon(Icons.search_outlined, size: 86),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text(
                  L10n.of(
                    context,
                  ).noUsersFoundWithQuery(controller.controller.text),
                  style: TextStyle(color: theme.colorScheme.primary),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          );
        }
        return ListView(
          children: [
            for (final contact in profiles)
              ListTile(
                leading: Avatar(
                  name: contact.displayName ?? contact.userId.localpart,
                  mxContent: contact.avatarUrl,
                  presenceUserId: contact.userId,
                ),
                title: Text(contact.displayName ?? contact.userId.localpart),
                subtitle: Text('Matrix · ${contact.userId}'),
                onTap: () => controller.openUserModal(contact),
              ),
            for (final hit in hits)
              ListTile(
                leading: Avatar(name: hit.name, mxContent: hit.avatar),
                title: Text(hit.name),
                subtitle: Text(
                  [
                    hit.network.label,
                    hit.detail,
                  ].where((s) => s.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                enabled: !controller.groupMode || controller.canPick(hit),
                selected: controller.groupMode && controller.isPicked(hit),
                trailing: !controller.groupMode
                    ? null
                    : Icon(
                        controller.isPicked(hit)
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                      ),
                onTap: () => controller.groupMode
                    ? controller.togglePick(hit)
                    : controller.openNetworkHit(hit),
              ),
          ],
        );
      },
    );
  }
}

/// Group mode: who has been picked so far, and the button that starts the
/// chat with them.
class _GroupBar extends StatelessWidget {
  final NewPrivateChatController controller;
  const _GroupBar(this.controller);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final picks = controller.groupPicks;
    return Material(
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: picks.isEmpty
                  ? Text(
                      'Tap the people to message together',
                      style: TextStyle(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final pick in picks)
                            InputChip(
                              label: Text(pick.name),
                              onDeleted: () => controller.togglePick(pick),
                            ),
                        ],
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: picks.isEmpty ? null : controller.startGroup,
              child: const Text('New conversation'),
            ),
          ],
        ),
      ),
    );
  }
}
