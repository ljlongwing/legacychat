// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/merge_contacts_dialog.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/legacy_options.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: see, add and remove the chats of [room]'s merged contact, and
/// name it. Saved on "Save"; returns true if anything was saved.
Future<bool> showEditMergedContactDialog(
  BuildContext context,
  Room room,
) async =>
    await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _EditMergedContactDialog(room),
    ) ??
    false;

class _EditMergedContactDialog extends StatefulWidget {
  final Room room;
  const _EditMergedContactDialog(this.room);

  @override
  State<_EditMergedContactDialog> createState() =>
      _EditMergedContactDialogState();
}

class _EditMergedContactDialogState extends State<_EditMergedContactDialog> {
  late final List<String> original;
  late final List<String> ids;
  late final TextEditingController name;
  late final TextEditingController note;
  late final TextEditingController pronounce;

  Client get client => widget.room.client;

  @override
  void initState() {
    super.initState();
    original = client.mergedGroupOf(widget.room.id)?.rooms ?? [widget.room.id];
    ids = [...original];
    name = TextEditingController(text: client.mergedName(widget.room.id));
    note = TextEditingController(text: widget.room.contactNote);
    pronounce = TextEditingController(text: widget.room.contactPronounce);
  }

  @override
  void dispose() {
    name.dispose();
    note.dispose();
    pronounce.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final added = await showMergeContactsDialog(
      context,
      widget.room,
      exclude: ids.toSet(),
    );
    if (added == null || !mounted) return;
    setState(() => ids.addAll(added.where((id) => !ids.contains(id))));
  }

  Future<void> _save(List<String> members) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        if (members.length > 1 || original.length > 1) {
          await client.setMergedGroup(original, members, name.text);
        }
        if (note.text.trim() != widget.room.contactNote) {
          // Every chat of the person, including ones just added.
          await Future.wait([
            for (final id in {...original, ...members})
              if (client.getRoomById(RoomId(id)) != null)
                client.setAccountDataPerRoom(
                  client.userID!,
                  RoomId(id),
                  contactNoteKey,
                  {'text': note.text.trim()},
                ),
          ]);
        }
        if (pronounce.text.trim() != widget.room.contactPronounce) {
          await Future.wait([
            for (final id in {...original, ...members})
              if (client.getRoomById(RoomId(id)) != null)
                client.setAccountDataPerRoom(
                  client.userID!,
                  RoomId(id),
                  contactPronounceKey,
                  {'text': pronounce.text.trim()},
                ),
          ]);
        }
      },
    );
    if (result.error == null && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MatrixLocals(L10n.of(context));
    return AlertDialog(
      title: const Text('Contact'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: .min,
          children: [
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: 'Name',
                hintText: widget.room.getLocalizedDisplayname(i18n),
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final id in ids)
                    Builder(
                      builder: (context) {
                        final room = client.getRoomById(RoomId(id));
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            room?.getLocalizedDisplayname(i18n) ?? id,
                          ),
                          subtitle: Text(
                            room == null
                                ? 'Chat left'
                                : [
                                    room.bridgeProtocolName ?? 'Matrix',
                                    ?client.phoneNumberFor(
                                      room.directChatMatrixID,
                                    ),
                                    if (room.lastEvent case final e?)
                                      'last message ${e.originServerTs.localizedTimeShort(context)}',
                                  ].join(' · '),
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove from merge',
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () => setState(() => ids.remove(id)),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _add,
                icon: const Icon(Icons.add),
                label: const Text('Add chats…'),
              ),
            ),
            if (ids.length < 2 && original.length > 1)
              const Text('Fewer than two chats: saving unmerges them.'),
            if (serverCopiesAllowed())
              TextField(
                controller: pronounce,
                decoration: const InputDecoration(
                  labelText: 'Pronounce as',
                  hintText: 'How read aloud says the name, e.g. Shee-oh-bahn',
                ),
              ),
            if (serverCopiesAllowed())
              TextField(
                controller: note,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Note',
                  hintText: 'Anything to remember about them (all devices)',
                ),
              ),
          ],
        ),
      ),
      actions: [
        if (original.length > 1)
          TextButton(
            onPressed: () => _save(const []),
            child: Text(
              'Unmerge all',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(L10n.of(context).cancel),
        ),
        FilledButton(onPressed: () => _save(ids), child: const Text('Save')),
      ],
    );
  }
}
