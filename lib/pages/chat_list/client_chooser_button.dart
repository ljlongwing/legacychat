// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:async/async.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/saved_messages.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;

import '../../utils/fluffy_share.dart';
import 'chat_list.dart';

/// LJ fork: drives the badge on the avatar while incognito is on.
final incognitoOn = ValueNotifier<bool>(AppSettings.incognito.value);

class ClientChooserButton extends StatelessWidget {
  final ChatListController controller;

  const ClientChooserButton(this.controller, {super.key});

  List<PopupMenuEntry<Object>> _bundleMenuItems(BuildContext context) {
    final matrix = Matrix.of(context);
    final bundles = matrix.accountBundles.keys.toList()
      ..sort(
        (a, b) => a!.isValidMatrixIdStrict() == b!.isValidMatrixIdStrict()
            ? 0
            : a.isValidMatrixIdStrict() && !b.isValidMatrixIdStrict()
            ? -1
            : 1,
      );
    return <PopupMenuEntry<Object>>[
      PopupMenuItem(
        value: SettingsAction.setStatus,
        child: Row(
          children: [
            const Icon(Icons.edit_outlined),
            const SizedBox(width: 18),
            Text(L10n.of(context).setStatus),
          ],
        ),
      ),
      PopupMenuItem(
        value: SettingsAction.invite,
        child: Row(
          children: [
            Icon(Icons.adaptive.share_outlined),
            const SizedBox(width: 18),
            Text(L10n.of(context).inviteContact),
          ],
        ),
      ),
      const PopupMenuItem(
        value: SettingsAction.saved,
        child: Row(
          children: [
            Icon(Icons.bookmarks_outlined),
            SizedBox(width: 18),
            Text('Saved messages'),
          ],
        ),
      ),
      PopupMenuItem(
        value: SettingsAction.incognito,
        child: Row(
          children: [
            Icon(
              AppSettings.incognito.value
                  ? Icons.visibility_off
                  : Icons.visibility_off_outlined,
            ),
            const SizedBox(width: 18),
            Text(AppSettings.incognito.value ? 'Incognito: on' : 'Incognito'),
          ],
        ),
      ),
      if (PlatformInfos.isAndroid && ReadAloud.inUse)
        PopupMenuItem(
          value: SettingsAction.pauseReadAloud,
          child: Row(
            children: [
              Icon(
                ReadAloud.pausedUntil == null
                    ? Icons.record_voice_over_outlined
                    : Icons.voice_over_off,
              ),
              const SizedBox(width: 18),
              Flexible(
                child: Text(switch (ReadAloud.pausedLabel) {
                  final label? => 'Read aloud: $label',
                  null => 'Pause read aloud…',
                }),
              ),
            ],
          ),
        ),
      PopupMenuItem(
        value: SettingsAction.settings,
        child: Row(
          children: [
            const Icon(Icons.settings_outlined),
            const SizedBox(width: 18),
            Text(L10n.of(context).settings),
          ],
        ),
      ),
      const PopupMenuDivider(),
      for (final bundle in bundles) ...[
        if (matrix.accountBundles[bundle]!.length != 1 ||
            matrix.accountBundles[bundle]!.single!.userID != bundle)
          PopupMenuItem(
            value: null,
            child: Column(
              crossAxisAlignment: .start,
              mainAxisSize: .min,
              children: [
                Text(
                  bundle!,
                  style: TextStyle(
                    color: Theme.of(context).textTheme.titleMedium!.color,
                    fontSize: 14,
                  ),
                ),
                const Divider(height: 1),
              ],
            ),
          ),
        ...matrix.accountBundles[bundle]!
            .whereType<Client>()
            .where((client) => client.isLogged())
            .map(
              (client) => PopupMenuItem(
                value: client,
                child: FutureBuilder<Profile?>(
                  future: client.fetchOwnProfile(),
                  builder: (context, snapshot) {
                    final displayname =
                        snapshot.data?.displayName ?? client.userID!.localpart;
                    return Row(
                      key: ValueKey('switch_account_$displayname'),
                      children: [
                        Avatar(
                          mxContent: snapshot.data?.avatarUrl,
                          name: displayname,
                          size: 32,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            displayname,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => controller.editBundlesForAccount(
                            client.userID,
                            bundle,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
      ],
      PopupMenuItem(
        value: SettingsAction.addAccount,
        child: Row(
          children: [
            const Icon(Icons.person_add_outlined),
            const SizedBox(width: 18),
            Text(L10n.of(context).addAccount),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final matrix = Matrix.of(context);
    final client = Result(() => matrix.client).asValue?.value;

    var clientCount = 0;
    matrix.accountBundles.forEach((key, value) => clientCount += value.length);
    return FutureBuilder<Profile>(
      future: client?.isLogged() == true ? client?.fetchOwnProfile() : null,
      builder: (context, snapshot) => Material(
        clipBehavior: Clip.hardEdge,
        borderRadius: BorderRadius.circular(99),
        color: Colors.transparent,
        child: PopupMenuButton<Object>(
          key: Key('accounts_and_settings_buttons'),
          tooltip: L10n.of(context).accountsAndSettings,
          onSelected: (o) => _clientSelected(o, context),
          itemBuilder: _bundleMenuItems,
          // LJ fork: lives at the bottom of the side rail as your avatar.
          padding: EdgeInsets.zero,
          icon: ValueListenableBuilder(
            valueListenable: incognitoOn,
            builder: (context, incognito, avatar) => incognito
                ? Badge(
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.inverseSurface,
                    padding: const EdgeInsets.all(2),
                    offset: const Offset(2, 2),
                    alignment: AlignmentDirectional.bottomEnd,
                    label: Icon(
                      Icons.visibility_off,
                      size: 12,
                      color: Theme.of(context).colorScheme.onInverseSurface,
                    ),
                    child: avatar,
                  )
                : avatar!,
            child: Avatar(
              mxContent: snapshot.data?.avatarUrl,
              name: snapshot.data?.displayName ?? client?.userID?.localpart,
              size: 34 * AppSettings.avatarSizeFactor.value,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _clientSelected(Object object, BuildContext context) async {
    if (object is Client) {
      controller.setActiveClient(object);
    } else if (object is String) {
      controller.setActiveBundle(object);
    } else if (object is SettingsAction) {
      switch (object) {
        case SettingsAction.addAccount:
          if (!context.mounted) return;
          context.go('/rooms/settings/addaccount');
          break;
        case SettingsAction.invite:
          FluffyShare.shareInviteLink(context);
          break;
        case SettingsAction.settings:
          context.go('/rooms/settings');
          break;
        case SettingsAction.setStatus:
          controller.setStatus();
          break;
        case SettingsAction.saved:
          showSavedMessages(context, Matrix.of(context).client);
          break;
        case SettingsAction.pauseReadAloud:
          await ReadAloud.togglePause(context);
          break;
        case SettingsAction.incognito:
          final on = !AppSettings.incognito.value;
          incognitoOn.value = on;
          AppSettings.incognito.setItem(on).then((_) {
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  on
                      ? 'Incognito on: opening a chat no longer marks it read, '
                            'here or on the other network'
                      : 'Incognito off',
                ),
              ),
            );
          });
          break;
      }
    }
  }
}

enum SettingsAction {
  addAccount,
  setStatus,
  invite,
  settings,
  saved,
  incognito,
  pauseReadAloud,
}
