// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: Android app icon choice (activity-alias per icon, AppIcon.kt).
abstract class AppIconChoice {
  static const _channel = MethodChannel(
    'io.github.ljlongwing.legacychat/app_icon',
  );

  /// Name -> the shield color shown as a swatch.
  static const choices = {
    'Classic': Color(0xFF1E2D4D),
    'Crimson': Color(0xFF8E1B22),
    'Forest': Color(0xFF1F5A2E),
    'Midnight': Color(0xFF222326),
    'Purple': Color(0xFF4E2468),
  };

  static Future<String> current() async =>
      await _channel.invokeMethod<String>('get') ?? 'Classic';

  static Future<void> show(BuildContext context) async {
    final selected = await current();
    if (!context.mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('App icon'),
        children: [
          for (final e in choices.entries)
            ListTile(
              leading: CircleAvatar(backgroundColor: e.value, radius: 14),
              title: Text(e.key),
              trailing: e.key == selected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop(e.key),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: Text(
              'Your home screen may take a moment to update; a home-screen '
              'shortcut to LegacyChat may need to be added again.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
    if (choice == null || choice == selected) return;
    await _channel.invokeMethod('set', choice);
  }
}
