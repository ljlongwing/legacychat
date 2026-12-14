// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/network_sounds.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: pick a notification sound for each bridged network.
Future<void> showNetworkSoundsDialog(BuildContext context, Client client) {
  final networks = NetworkSounds.networksIn(client);
  return showDialog(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Sound per network'),
        content: SizedBox(
          width: 420,
          child: networks.isEmpty
              ? const Text('No bridged chats yet.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    if (PlatformInfos.isAndroid)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Tap a network to choose its sound in Android settings. '
                          'Other chats keep the normal message sound.',
                        ),
                      ),
                    for (final network in networks)
                      PlatformInfos.isAndroid
                          ? ListTile(
                              leading: const Icon(Icons.music_note_outlined),
                              title: Text(network),
                              trailing: const Icon(Icons.open_in_new),
                              onTap: () =>
                                  NetworkSounds.openAndroidChannel(network),
                            )
                          : ListTile(
                              title: Text(network),
                              trailing: DropdownButton<String>(
                                value: NetworkSounds.windowsSoundOf(network),
                                items: [
                                  for (final e
                                      in NetworkSounds.windowsChoices.entries)
                                    DropdownMenuItem(
                                      value: e.key,
                                      child: Text(e.value),
                                    ),
                                ],
                                onChanged: (v) async {
                                  if (v == null) return;
                                  await NetworkSounds.setWindowsSound(
                                    network,
                                    v,
                                  );
                                  setState(() {});
                                },
                              ),
                            ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}
