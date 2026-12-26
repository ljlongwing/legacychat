// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/pages/new_private_chat/new_private_chat_view.dart';
import 'package:fluffychat/pages/new_private_chat/qr_scanner_modal.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/fluffy_share.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/adaptive_dialogs/user_dialog.dart';

class NewPrivateChat extends StatefulWidget {
  final String? deeplink;
  const NewPrivateChat({super.key, required this.deeplink});

  @override
  NewPrivateChatController createState() => NewPrivateChatController();
}

class NewPrivateChatController extends State<NewPrivateChat> {
  final TextEditingController controller = TextEditingController();
  final FocusNode textFieldFocus = FocusNode();

  Future<List<Profile>>? searchResponse;

  // LJ fork: network chips. null = All; '' = Matrix; else a bridge name.
  String? network;
  late final Future<List<ChatNetwork>> networks = ChatNetwork.load(
    Matrix.of(context).client,
  );
  Future<List<NetworkHit>>? networkHits;

  void selectNetwork(String? name) {
    setState(() => network = name);
    searchUsers();
  }

  // Group mode: tapping people collects them instead of opening a chat.
  bool groupMode = false;
  final List<NetworkHit> groupPicks = [];

  void toggleGroupMode() {
    setState(() {
      groupMode = !groupMode;
      groupPicks.clear();
    });
    searchUsers();
  }

  bool isPicked(NetworkHit hit) => groupPicks.any((p) => _samePerson(p, hit));

  /// A group is on one network: the first pick decides which.
  bool canPick(NetworkHit hit) =>
      groupPicks.isEmpty || groupPicks.first.network == hit.network;

  static bool _samePerson(NetworkHit a, NetworkHit b) =>
      a.network == b.network && (a.userId ?? a.id) == (b.userId ?? b.id);

  void togglePick(NetworkHit hit) {
    setState(() {
      if (isPicked(hit)) {
        groupPicks.removeWhere((p) => _samePerson(p, hit));
      } else {
        groupPicks.add(hit);
      }
    });
    // Ready for the next name.
    if (controller.text.isNotEmpty) {
      controller.clear();
      searchUsers();
    }
    textFieldFocus.requestFocus();
  }

  Future<void> startGroup() async {
    final picks = List.of(groupPicks);
    if (picks.isEmpty) return;
    final client = Matrix.of(context).client;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => picks.length == 1
          ? picks.single.openDm(client)
          : picks.first.network.createGroup(client, picks),
    );
    final roomId = result.result;
    if (roomId == null || !mounted) return;
    context.go('/rooms/$roomId');
  }

  bool get _searchMatrix => !groupMode && (network == null || network == '');

  Timer? _searchCoolDown;

  static const Duration _coolDown = Duration(milliseconds: 500);

  @override
  void initState() {
    super.initState();

    final deeplink = widget.deeplink;
    if (deeplink != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        UrlLauncher(context, deeplink).openMatrixToUrl();
      });
    }
  }

  Future<void> searchUsers([String? input]) async {
    final searchTerm = input ?? controller.text;
    // A single network with an empty query browses its contacts, and so does
    // picking people for a group.
    if (searchTerm.isEmpty &&
        !groupMode &&
        (network == null || network == '')) {
      _searchCoolDown?.cancel();
      setState(() {
        searchResponse = _searchCoolDown = null;
        networkHits = null;
      });
      return;
    }

    _searchCoolDown?.cancel();
    _searchCoolDown = Timer(searchTerm.isEmpty ? Duration.zero : _coolDown, () {
      setState(() {
        searchResponse = _searchMatrix && searchTerm.isNotEmpty
            ? _searchUser(searchTerm)
            : Future.value(const []);
        networkHits = network == ''
            ? Future.value(const [])
            : _searchNetworks(searchTerm);
      });
    });
  }

  Future<List<NetworkHit>> _searchNetworks(String q) async {
    final all = await networks;
    final picked = network == null
        ? all
        : all.where((n) => n.api.name == network).toList();
    final results = await Future.wait(
      picked.map((n) => n.search(q).catchError((_) => <NetworkHit>[])),
    );
    return results.expand((r) => r).toList();
  }

  Future<void> openNetworkHit(NetworkHit hit) async {
    final client = Matrix.of(context).client;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => hit.openDm(client),
    );
    final roomId = result.result;
    if (roomId == null || !mounted) return;
    context.go('/rooms/$roomId');
  }

  Future<List<Profile>> _searchUser(String searchTerm) async {
    final result = await Matrix.of(
      context,
    ).client.searchUserDirectory(searchTerm);
    final profiles = result.results
      ..removeWhere((p) => isBridgeGhost(p.userId));

    if (searchTerm.isValidMatrixIdStrict() &&
        searchTerm.sigil == '@' &&
        !profiles.any((profile) => profile.userId == searchTerm)) {
      profiles.add(Profile(userId: UserId(searchTerm)));
    }

    return profiles;
  }

  void inviteAction() => FluffyShare.shareInviteLink(context);

  Future<void> openScannerAction() async {
    final l10n = L10n.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (PlatformInfos.isAndroid) {
      final info = await DeviceInfoPlugin().androidInfo;
      if (!mounted) return;
      if (info.version.sdkInt < 21) {
        scaffoldMessenger.showSnackBar(
          SnackBar(content: Text(l10n.unsupportedAndroidVersionLong)),
        );
        return;
      }
    }
    if (!mounted) return;
    await showAdaptiveBottomSheet(
      context: context,
      builder: (_) => QrScannerModal(
        onScan: (link) => UrlLauncher(context, link).openMatrixToUrl(),
      ),
    );
  }

  Future<void> copyUserId() async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);
    await Clipboard.setData(
      ClipboardData(text: Matrix.of(context).client.userID!),
    );
    if (!mounted) return;
    scaffoldMessenger.showSnackBar(
      SnackBar(content: Text(l10n.copiedToClipboard)),
    );
  }

  void openUserModal(Profile profile) =>
      UserDialog.show(context: context, profile: profile);

  @override
  void dispose() {
    controller.dispose();
    textFieldFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NewPrivateChatView(this);
}
