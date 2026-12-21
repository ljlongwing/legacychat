// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: pick any number of chats to merge with [room]. The search starts
/// on the chat's own name and filters as you type; ticked chats stay listed.
/// [exclude] replaces the default: the room and its current merge.
Future<List<String>?> showMergeContactsDialog(
  BuildContext context,
  Room room, {
  Set<String>? exclude,
}) => showDialog<List<String>>(
  context: context,
  useRootNavigator: true,
  builder: (_) => _MergeContactsDialog(room, exclude),
);

class _MergeContactsDialog extends StatefulWidget {
  final Room room;
  final Set<String>? exclude;
  const _MergeContactsDialog(this.room, this.exclude);

  @override
  State<_MergeContactsDialog> createState() => _MergeContactsDialogState();
}

class _MergeContactsDialogState extends State<_MergeContactsDialog> {
  late final TextEditingController search;
  final selected = <String>{};

  /// Network contacts with no chat yet (e.g. a phone contact never texted):
  /// picking one starts the chat, then merges it.
  List<NetworkHit> contacts = const [];
  final pickedContacts = <NetworkHit>{};

  String _name(Room r) =>
      r.getLocalizedDisplayname(MatrixLocals(L10n.of(context)));

  @override
  void initState() {
    super.initState();
    final name = widget.room.mergedDisplayname(
      const MatrixDefaultLocalizations(),
    );
    // Selected, so typing replaces the suggestion.
    search = TextEditingController(text: name)
      ..selection = TextSelection(baseOffset: 0, extentOffset: name.length);
    if (widget.room.isDirectChat) _loadContacts();
  }

  Future<void> _loadContacts() async {
    final found = <NetworkHit>[];
    for (final n in await ChatNetwork.load(widget.room.client)) {
      try {
        found.addAll(await n.search('')); // contact-list networks only
      } catch (_) {}
    }
    if (mounted) setState(() => contacts = found);
  }

  void _toggleContact(NetworkHit h) =>
      setState(() => pickedContacts.remove(h) || pickedContacts.add(h));

  int get _picked => selected.length + pickedContacts.length;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(
    () => selected.contains(id) ? selected.remove(id) : selected.add(id),
  );

  @override
  Widget build(BuildContext context) {
    final client = widget.room.client;
    final taken =
        widget.exclude ??
        {widget.room.id, ...client.mergedWith(widget.room.id).map((r) => r.id)};
    final words = search.text.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.length < 2);
    final rooms =
        client.rooms
            // Same kind as the chat being merged: 1:1 with 1:1, group with group.
            .where(
              (r) =>
                  !r.isSpace &&
                  !taken.contains(r.id) &&
                  r.isDirectChat == widget.room.isDirectChat,
            )
            .where((r) {
              if (selected.contains(r.id)) return true;
              final name = _name(r).toLowerCase();
              return words.any(name.contains);
            })
            .toList()
          ..sort((a, b) {
            final picked =
                (selected.contains(b.id) ? 1 : 0) -
                (selected.contains(a.id) ? 1 : 0);
            if (picked != 0) return picked;
            return b.latestEventReceivedTime.compareTo(
              a.latestEventReceivedTime,
            );
          });
    final hits = contacts
        .where(
          (h) =>
              h.dmRoomId == null ||
              client.getRoomById(RoomId(h.dmRoomId!))?.membership !=
                  Membership.join,
        )
        .where(
          (h) =>
              pickedContacts.contains(h) ||
              words.any(h.name.toLowerCase().contains),
        )
        .take(30)
        .toList();

    return AlertDialog(
      title: Text('Merge ${_name(widget.room)} with…'),
      content: SizedBox(
        width: 420,
        // Fits above the phone keyboard, so the list and buttons stay visible.
        height:
            (MediaQuery.sizeOf(context).height -
                    MediaQuery.viewInsetsOf(context).bottom -
                    260)
                .clamp(160.0, 460.0),
        child: Column(
          children: [
            TextField(
              controller: search,
              // Phones: no keyboard until the search box is tapped.
              autofocus: !PlatformInfos.isMobile,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search chats',
              ),
              onChanged: (_) => setState(() {}),
              // Enter ticks the only match, so a quick search needs no mouse.
              onSubmitted: (_) {
                final unpicked = rooms
                    .where((r) => !selected.contains(r.id))
                    .toList();
                if (unpicked.length == 1) _toggle(unpicked.single.id);
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: rooms.isEmpty && hits.isEmpty
                  ? const Center(child: Text('No matching chats'))
                  : ListView(
                      children: [
                        for (final r in rooms.take(60))
                          CheckboxListTile(
                            dense: true,
                            value: selected.contains(r.id),
                            onChanged: (_) => _toggle(r.id),
                            title: Text(_name(r)),
                            subtitle: Text(r.bridgeProtocolName ?? 'Matrix'),
                          ),
                        for (final h in hits)
                          CheckboxListTile(
                            dense: true,
                            value: pickedContacts.contains(h),
                            onChanged: (_) => _toggleContact(h),
                            title: Text(h.name),
                            subtitle: Text(
                              '${h.network.label} contact · no chat yet',
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(L10n.of(context).cancel),
        ),
        FilledButton(
          onPressed: _picked == 0
              ? null
              : () async {
                  final ids = selected.toList();
                  if (pickedContacts.isNotEmpty) {
                    final made = await showFutureLoadingDialog(
                      context: context,
                      future: () => Future.wait(
                        pickedContacts.map((h) => h.openDm(client)),
                      ),
                    );
                    final dms = made.result;
                    if (dms == null) return;
                    ids.addAll(dms);
                  }
                  if (context.mounted) Navigator.of(context).pop(ids);
                },
          child: Text(_picked == 0 ? 'Merge' : 'Merge ${_picked + 1} chats'),
        ),
      ],
    );
  }
}
