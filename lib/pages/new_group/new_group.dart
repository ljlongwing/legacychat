// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/connect_networks/bridge_api.dart';
import 'package:fluffychat/pages/new_group/new_group_view.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/chat_continuity.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';

class NewGroup extends StatefulWidget {
  final CreateGroupType createGroupType;
  final String? spaceId;

  /// LJ fork: a bridged chat whose people start out picked, for adding
  /// someone on a network where that makes a new group.
  final String? fromRoomId;
  const NewGroup({
    this.createGroupType = CreateGroupType.group,
    this.spaceId,
    this.fromRoomId,
    super.key,
  });

  @override
  NewGroupController createState() => NewGroupController();
}

class NewGroupController extends State<NewGroup> {
  TextEditingController nameController = TextEditingController();

  sdk.CreateRoomPreset createRoomPreset = sdk.CreateRoomPreset.privateChat;

  Uint8List? avatar;

  Uri? avatarUrl;

  // Until the people of [NewGroup.fromRoomId] are in: creating before that
  // would make an empty Matrix room.
  late bool loading = widget.fromRoomId != null;

  bool isSearching = false;

  List<Profile> selectedUsers = [];

  final TextEditingController searchController = TextEditingController();

  List<Profile> foundUsers = [];

  // LJ fork: people on bridged networks can be picked too. Everyone picked
  // has to be on one network, which decides where the group is made: a
  // Matrix room, or a group chat on that network (a group text on SMS).
  late final Future<List<ChatNetwork>> _groupNetworks = _loadGroupNetworks();

  List<NetworkHit> foundContacts = [];

  List<NetworkHit> selectedContacts = [];

  /// The network the group will be made on; null for a Matrix room.
  ChatNetwork? get groupNetwork => selectedContacts.firstOrNull?.network;

  Future<List<ChatNetwork>> _loadGroupNetworks() async {
    if (createGroupType != CreateGroupType.group || widget.spaceId != null) {
      return const [];
    }
    try {
      final networks = await ChatNetwork.load(Matrix.of(context).client);
      final types = await Future.wait(networks.map((n) => n.groupType()));
      final able = [
        for (final (i, network) in networks.indexed)
          if (types[i] != null) network,
      ];
      await _pickPeopleOf(widget.fromRoomId, able);
      return able;
    } catch (_) {
      return const []; // no add-on, or offline: Matrix groups only
    } finally {
      if (widget.fromRoomId != null && !startedFromChat) _backToChat();
    }
  }

  void _backToChat() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Can\'t add people here: this network can\'t start groups from '
          'LegacyChat, or can\'t be reached right now.',
        ),
      ),
    );
    context.go('/rooms/${widget.fromRoomId}');
  }

  /// Starts with everyone from the chat [roomId] picked, if they are all on
  /// one of [networks].
  Future<void> _pickPeopleOf(String? roomId, List<ChatNetwork> networks) async {
    if (roomId == null) return;
    final room = Matrix.of(context).client.getRoomById(RoomId(roomId));
    if (room == null) return;
    await room.requestParticipants();
    final people = room.bridgedPeople;
    for (final network in networks) {
      final picks = people
          .map((user) => NetworkHit.fromBridgedUser(network, user))
          .toList();
      if (picks.isEmpty || picks.contains(null) || !mounted) continue;
      setState(() {
        selectedContacts = picks.nonNulls.toList();
        startedFromChat = true;
        loading = false;
      });
      return;
    }
  }

  /// Whether the picks came from an existing chat ([NewGroup.fromRoomId]).
  bool startedFromChat = false;

  bool isContactSelected(NetworkHit contact) =>
      selectedContacts.any(contact.isSamePerson);

  bool canPickContact(NetworkHit contact) =>
      selectedUsers.isEmpty &&
      (groupNetwork == null || groupNetwork == contact.network);

  /// Contacts to list: once someone is picked, only their network's.
  Iterable<NetworkHit> get shownContacts => foundContacts.where(
    (c) => groupNetwork == null || groupNetwork == c.network,
  );

  /// shortcut: the page builds every row, so thousands of contacts would
  /// freeze it; make the list lazy if people miss scrolling through them all.
  static const maxShownContacts = 50;

  bool get canPickUsers => selectedContacts.isEmpty;

  void toggleContact(NetworkHit contact) {
    setState(() {
      if (isContactSelected(contact)) {
        selectedContacts.removeWhere(contact.isSamePerson);
      } else {
        selectedContacts.add(contact);
      }
    });
  }

  /// Contacts for [searchTerm] on the networks that can make groups, and the
  /// Matrix users left once those networks' own accounts are taken out.
  Future<void> _searchContacts(String searchTerm) async {
    final networks = await _groupNetworks;
    if (networks.isEmpty) return;
    final results = await Future.wait(
      networks.map(
        (n) => n.search(searchTerm).catchError((_) => <NetworkHit>[]),
      ),
    );
    if (!mounted || searchController.text.trim().toLowerCase() != searchTerm) {
      return;
    }
    setState(() {
      foundContacts = results.expand((r) => r).toList();
      foundUsers = foundUsers
          .where((user) => !isBridgeGhost(user.userId))
          .toList();
    });
  }

  Future<void> _createOnNetwork(ChatNetwork network) async {
    final client = Matrix.of(context).client;
    if (selectedContacts.length == 1) {
      final roomId = await selectedContacts.single.openDm(client);
      if (mounted) context.go('/rooms/$roomId');
      return;
    }
    final (:roomId, :notAdded) = await network.createGroup(
      client,
      selectedContacts,
      name: nameController.text.trim(),
    );
    final earlier = startedFromChat
        ? client.getRoomById(RoomId(widget.fromRoomId!))
        : null;
    final created = client.getRoomById(RoomId(roomId));
    if (earlier != null && created != null) {
      // The group exists by now, so a missing link is no reason to stop.
      await earlier
          .continueIn(created)
          .catchError((e, s) => sdk.Logs().w('Linking the chats failed', e, s));
    }
    if (!mounted) return;
    if (notAdded > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${network.label} didn\'t add $notAdded of the people you picked.',
          ),
        ),
      );
    }
    context.go('/rooms/$roomId');
  }

  CreateGroupType get createGroupType => widget.createGroupType;

  Future<void> selectPhoto() async {
    final photo = await selectFiles(
      context,
      type: FileType.image,
      allowMultiple: false,
    );
    final bytes = await photo.singleOrNull?.readAsBytes();

    setState(() {
      avatarUrl = null;
      avatar = bytes;
    });
  }

  Future<void> _createGroup() async {
    if (!mounted) return;
    final client = Matrix.of(context).client;

    final roomId = await client.createGroupChat(
      visibility: createRoomPreset == sdk.CreateRoomPreset.publicChat
          ? sdk.Visibility.public
          : sdk.Visibility.private,
      preset: createRoomPreset,
      invite: selectedUsers.isEmpty
          ? null
          : selectedUsers.map((profile) => profile.userId).toList(),
      groupName: nameController.text.isNotEmpty ? nameController.text : null,
      powerLevelContentOverride:
          createRoomPreset == sdk.CreateRoomPreset.publicChat
          ? null
          : {
              'events': {MatrixRtcCallMember.eventType: 0},
            },
      initialState: [
        if (avatar != null)
          sdk.StateEvent(
            type: sdk.EventTypes.RoomAvatar,
            content: {'url': avatarUrl.toString()},
          ),
      ],
    );
    await _addToSpace(roomId);
    if (!mounted) return;

    if (widget.spaceId != null) {
      context.go('/rooms?spaceId=${widget.spaceId}');
    } else {
      context.go('/rooms/$roomId');
    }
  }

  Future<void> searchUsers() async {
    final searchTerm = searchController.text.trim().toLowerCase();
    if (searchTerm.isEmpty) {
      final foundUsersMap = <String, Profile>{};
      for (final room in Matrix.of(context).client.rooms) {
        final userId = room.directChatMatrixID;
        if (userId == null) continue;
        final user = room.unsafeGetUserFromMemoryOrFallback(userId);
        foundUsersMap[userId] = Profile(
          userId: userId,
          displayName: user.displayName,
          avatarUrl: user.avatarUrl,
        );
      }
      setState(() {
        foundUsers = foundUsersMap.values.toList();
      });
      await _searchContacts(searchTerm);
      return;
    }

    setState(() {
      isSearching = true;
    });

    try {
      final result = await Matrix.of(
        context,
      ).client.searchUserDirectory(searchTerm);
      if (!mounted) return;
      setState(() {
        foundUsers = result.results;
      });
      await _searchContacts(searchTerm);
    } finally {
      // Contact lists can take a while: the screen may be gone by now.
      if (mounted) {
        setState(() {
          isSearching = false;
        });
      }
    }
  }

  Future<void> _createSpace() async {
    if (!mounted) return;
    final spaceId = await Matrix.of(context).client.createRoom(
      preset: createRoomPreset,
      creationContent: {'type': RoomCreationTypes.mSpace},
      visibility: createRoomPreset == sdk.CreateRoomPreset.publicChat
          ? sdk.Visibility.public
          : null,
      invite: selectedUsers.isEmpty
          ? null
          : selectedUsers.map((profile) => profile.userId).toList(),
      name: nameController.text.trim(),
      powerLevelContentOverride: {'events_default': 100},
      initialState: [
        if (avatar != null)
          sdk.StateEvent(
            type: sdk.EventTypes.RoomAvatar,
            content: {'url': avatarUrl.toString()},
          ),
      ],
    );
    await _addToSpace(spaceId);
    if (!mounted) return;
    if (widget.spaceId != null) {
      context.go('/rooms?spaceId=${widget.spaceId}');
    } else {
      context.pop<String>(spaceId);
    }
  }

  Future<void> _addToSpace(String roomId) async {
    final spaceId = widget.spaceId;
    if (spaceId != null) {
      final activeSpace = Matrix.of(
        context,
      ).client.getRoomById(RoomId(spaceId));
      if (activeSpace == null) {
        throw Exception('Can not add group to space: Space not found $spaceId');
      }
      await activeSpace.postLoad();
      await activeSpace.setSpaceChild(roomId);
    }
  }

  Future<void> submitAction([_]) async {
    final client = Matrix.of(context).client;

    try {
      if (nameController.text.trim().isEmpty &&
          createGroupType == CreateGroupType.space) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(L10n.of(context).pleaseFillOut)));
        return;
      }
      if (nameController.text.trim().isEmpty &&
          selectedContacts.length > 1 &&
          groupNetwork!.groupNameRequired) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('A group on ${groupNetwork!.label} needs a name.'),
          ),
        );
        return;
      }

      setState(() {
        loading = true;
      });

      final network = groupNetwork;
      if (network != null) {
        await _createOnNetwork(network);
        return;
      }

      final avatar = this.avatar;
      avatarUrl ??= avatar == null ? null : await client.uploadContent(avatar);

      if (!mounted) return;

      switch (createGroupType) {
        case CreateGroupType.group:
          await _createGroup();
        case CreateGroupType.space:
          await _createSpace();
      }
    } catch (e, s) {
      sdk.Logs().d('Unable to create group', e, s);
      if (!mounted) return;
      setState(() {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              // The bridge's own words: "Must have at most 8 members…"
              e is BridgeException ? e.message : e.toLocalizedString(context),
            ),
          ),
        );
        loading = false;
      });
    }
  }

  Room? get space {
    final spaceId = widget.spaceId;
    if (spaceId == null) return null;
    return Matrix.of(context).client.getRoomById(RoomId(spaceId));
  }

  void toggleUser(Profile user) {
    setState(() {
      if (!selectedUsers.remove(user)) {
        selectedUsers.add(user);
      }
    });
  }

  @override
  void initState() {
    final space = this.space;
    if (space != null) {
      createRoomPreset = space.joinRules == JoinRules.public
          ? sdk.CreateRoomPreset.publicChat
          : sdk.CreateRoomPreset.privateChat;
    }
    searchUsers();

    super.initState();
  }

  Timer? _searchCoolDown;

  static const Duration _coolDown = Duration(milliseconds: 500);

  void onSearchTextChanged([String? input]) {
    final searchTerm = input ?? searchController.text;
    if (searchTerm.isEmpty) {
      _searchCoolDown?.cancel();
      setState(() {
        _searchCoolDown = null;
      });
      searchUsers();
      return;
    }
    _searchCoolDown?.cancel();
    _searchCoolDown = Timer(_coolDown, searchUsers);
  }

  void cancelSearch() {
    _searchCoolDown?.cancel();
    searchController.clear();
    searchUsers();
  }

  @override
  void dispose() {
    nameController.dispose();
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NewGroupView(this);

  void setCreateRoomPreset(sdk.CreateRoomPreset? value) {
    if (value == null) return;
    setState(() {
      createRoomPreset = value;
    });
  }
}

enum CreateGroupType { group, space }
