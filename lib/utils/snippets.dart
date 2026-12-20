// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: saved replies. Type ;name and a space in any chat and it turns
// into the saved text. Kept in account data so every device has them.

import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

const _snippetsType = 'io.github.ljlongwing.snippets';

/// [text] with a trailing ";name " replaced by its snippet, or null.
String? expandSnippet(String text, Map<String, String> snippets) {
  final m = RegExp(r'(^|\s);(\w+)\s$').firstMatch(text);
  final snippet = m == null ? null : snippets[m[2]!.toLowerCase()];
  if (snippet == null) return null;
  return '${text.substring(0, m!.start + m[1]!.length)}$snippet ';
}

extension Snippets on Client {
  Map<String, String> get snippets => {
    for (final e
        in (accountData[_snippetsType]?.content['snippets'] as Map? ?? {})
            .entries)
      if (e.value is String) '${e.key}': e.value as String,
  };

  Future<void> setSnippet(String name, String? text) {
    final all = snippets..remove(name);
    if (text != null) all[name] = text;
    return setAccountData(userID!, _snippetsType, {'snippets': all});
  }
}

Future<void> showSnippetsDialog(BuildContext context, Client client) =>
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          final all = client.snippets.entries.toList()
            ..sort((a, b) => a.key.compareTo(b.key));
          Future<void> edit([String? name]) async {
            final key =
                name ??
                (await showTextInputDialog(
                  context: context,
                  title: 'Snippet name',
                  message: 'You will type ;name to use it',
                  hintText: 'addr',
                  validator: (s) => RegExp(r'^\w+$').hasMatch(s.trim())
                      ? null
                      : 'Letters, digits and _ only',
                ))?.trim().toLowerCase();
            if (key == null || !context.mounted) return;
            final text = await showTextInputDialog(
              context: context,
              title: ';$key',
              initialText: client.snippets[key],
              minLines: 2,
              maxLines: 8,
            );
            if (text == null || text.trim().isEmpty) return;
            await client.setSnippet(key, text.trim());
            setState(() {});
          }

          return AlertDialog(
            title: const Text('Snippets'),
            content: SizedBox(
              width: 400,
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Text(
                    'Type ;name and a space in any chat to insert it.',
                  ),
                  for (final e in all)
                    ListTile(
                      title: Text(';${e.key}'),
                      subtitle: Text(e.value, maxLines: 2),
                      onTap: () => edit(e.key),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Delete',
                        onPressed: () async {
                          await client.setSnippet(e.key, null);
                          setState(() {});
                        },
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: edit, child: const Text('Add')),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
