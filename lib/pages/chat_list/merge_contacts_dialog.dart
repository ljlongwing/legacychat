// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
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
  }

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

    return AlertDialog(
      title: Text('Merge ${_name(widget.room)} with…'),
      content: SizedBox(
        width: 420,
        height: 460,
        child: Column(
          children: [
            TextField(
              controller: search,
              autofocus: true,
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
              child: rooms.isEmpty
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
          onPressed: selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(selected.toList()),
          child: Text(
            selected.isEmpty ? 'Merge' : 'Merge ${selected.length + 1} chats',
          ),
        ),
      ],
    );
  }
}
