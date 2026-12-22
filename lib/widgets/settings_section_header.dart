// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:material_ui/material_ui.dart';

/// LJ fork: heading of a settings group that says where its settings apply:
/// only here (AppSettings) or on every device (saved to the account).
class SettingsSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool allDevices;

  const SettingsSectionHeader.thisDevice(this.title, {super.key, this.subtitle})
    : allDevices = false;

  const SettingsSectionHeader.allDevices(this.title, {super.key, this.subtitle})
    : allDevices = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    final color = theme.colorScheme.onSurfaceVariant;
    return ListTile(
      title: Text(
        title,
        style: TextStyle(
          color: theme.colorScheme.secondary,
          fontWeight: FontWeight.bold,
        ),
      ),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Row(
        mainAxisSize: .min,
        spacing: 4,
        children: [
          Icon(
            allDevices
                ? Icons.cloud_sync_outlined
                : PlatformInfos.isMobile
                ? Icons.smartphone_outlined
                : Icons.computer_outlined,
            size: 16,
            color: color,
          ),
          Text(
            allDevices ? 'All your devices' : 'This device',
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
