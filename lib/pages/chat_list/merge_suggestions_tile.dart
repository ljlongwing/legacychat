// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: "Possible merges (N)" row above the chat list; tap to merge or
// dismiss each suggestion.

import 'package:fluffychat/utils/merge_suggestions.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class MergeSuggestionsTile extends StatelessWidget {
  final List<List<Room>> suggestions;
  const MergeSuggestionsTile(this.suggestions, {super.key});

  static String _label(List<Room> g) =>
      '${g.first.getLocalizedDisplayname()}: '
      '${g.map((r) => r.bridgeProtocolName ?? 'Matrix').join(', ')}';

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: const Icon(Icons.merge_type_outlined),
    title: Text('Possible merges (${suggestions.length})'),
    subtitle: const Text('Same person on several networks?'),
    onTap: () => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final g in suggestions)
              ListTile(
                title: Text(_label(g)),
                trailing: Row(
                  mainAxisSize: .min,
                  children: [
                    TextButton(
                      onPressed: () async {
                        Navigator.of(sheet).pop();
                        await showFutureLoadingDialog(
                          context: context,
                          future: () =>
                              g.first.client.dismissMergeSuggestion(g),
                        );
                      },
                      child: const Text('Not the same'),
                    ),
                    FilledButton(
                      onPressed: () async {
                        Navigator.of(sheet).pop();
                        await showFutureLoadingDialog(
                          context: context,
                          future: () => g.first.client.mergeRooms(g.first.id, [
                            for (final r in g.skip(1)) r.id,
                          ]),
                        );
                      },
                      child: const Text('Merge'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
