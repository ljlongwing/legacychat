// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/chat_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

String _name(BuildContext context, Room room) =>
    room.mergedDisplayname(MatrixLocals(L10n.of(context)));

String _networks(Room room) => {
  for (final r in [room, ...room.client.mergedWith(room.id)])
    r.bridgeProtocolName ?? 'Matrix',
}.join(', ');

/// LJ fork: Settings → Notifications row for everyone set to "Always notify".
class AlwaysNotifyTile extends StatefulWidget {
  final Client client;
  const AlwaysNotifyTile(this.client, {super.key});

  @override
  State<AlwaysNotifyTile> createState() => _AlwaysNotifyTileState();
}

class _AlwaysNotifyTileState extends State<AlwaysNotifyTile> {
  /// Synced from another phone, the list is there but the access may not be.
  bool _needsAccess = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _checkAccess);
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    if (!PlatformInfos.isAndroid) return;
    final access = await NetworkSounds.hasDndAccess();
    if (mounted) setState(() => _needsAccess = !access);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: widget.client.onSync.stream.where(
      (sync) =>
          sync.accountData?.any(
            (data) => data.type == AlwaysNotify.accountDataType,
          ) ??
          false,
    ),
    builder: (context, _) {
      final count = widget.client.alwaysNotifyChats.length;
      final warn = _needsAccess && count > 0;
      return Column(
        children: [
          ListTile(
            title: const Text('Always notify'),
            subtitle: Text(
              '${switch (count) {
                0 => 'Nobody yet',
                1 => '1 chat',
                _ => '$count chats',
              }}. Gets through Do Not Disturb, quiet hours and "Only pinned chats".',
            ),
            onTap: () async {
              await showDialog<void>(
                context: context,
                builder: (_) => _AlwaysNotifyDialog(widget.client),
              );
              if (mounted) setState(() {});
              await _checkAccess();
            },
          ),
          if (warn)
            ListTile(
              leading: Icon(
                Icons.warning_amber_outlined,
                color: Theme.of(context).colorScheme.error,
              ),
              title: const Text('Do Not Disturb still blocks them here'),
              subtitle: const Text(
                'Tap, then turn on LegacyChat on the page that opens.',
              ),
              onTap: NetworkSounds.openDndAccess,
            ),
        ],
      );
    },
  );
}

class _AlwaysNotifyDialog extends StatefulWidget {
  final Client client;
  const _AlwaysNotifyDialog(this.client);

  @override
  State<_AlwaysNotifyDialog> createState() => _AlwaysNotifyDialogState();
}

class _AlwaysNotifyDialogState extends State<_AlwaysNotifyDialog> {
  /// Null = the list; otherwise what was typed to find a chat to add.
  String? _search;

  Future<void> _toggle(Room room) async {
    await performChatAction(
      context,
      room,
      ChatContextAction.alwaysNotify,
      onGone: () {},
    );
    if (mounted) setState(() => _search = null);
  }

  @override
  Widget build(BuildContext context) {
    final search = _search?.trim().toLowerCase();
    final adding = search != null;
    final rooms = adding
        ? widget.client.rooms
              .where(
                (r) =>
                    r.membership == Membership.join &&
                    !r.isSpace &&
                    !r.alwaysNotify,
              )
              .toList()
              .collapseMerged()
              .where((r) => _name(context, r).toLowerCase().contains(search))
              .take(60)
              .toList()
        : widget.client.alwaysNotifyChats;
    return AlertDialog(
      title: Text(adding ? 'Add to Always notify' : 'Always notify'),
      content: SizedBox(
        width: 420,
        // Fits above the phone keyboard, so the list stays visible.
        height:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    260)
                .clamp(160.0, 460.0),
        child: Column(
          children: [
            if (adding)
              TextField(
                autofocus: !PlatformInfos.isMobile,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search chats',
                ),
                onChanged: (text) => setState(() => _search = text),
              ),
            Expanded(
              child: rooms.isEmpty
                  ? Center(
                      child: Text(
                        adding
                            ? 'No matching chats'
                            : 'Nobody yet. Add the people you never want to miss.',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView(
                      children: [
                        for (final room in rooms)
                          ListTile(
                            key: ValueKey(room.id),
                            contentPadding: EdgeInsets.zero,
                            title: Text(_name(context, room)),
                            subtitle: Text(
                              room.pushRuleState == PushRuleState.notify
                                  ? _networks(room)
                                  : '${_networks(room)} · Muted, so it stays silent',
                            ),
                            onTap: adding ? () => _toggle(room) : null,
                            trailing: adding
                                ? null
                                : IconButton(
                                    tooltip: 'Remove',
                                    icon: const Icon(Icons.close),
                                    onPressed: () => _toggle(room),
                                  ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: adding
          ? [
              TextButton(
                onPressed: () => setState(() => _search = null),
                child: Text(L10n.of(context).cancel),
              ),
            ]
          : [
              TextButton(
                onPressed: () => setState(() => _search = ''),
                child: const Text('Add'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
    );
  }
}
