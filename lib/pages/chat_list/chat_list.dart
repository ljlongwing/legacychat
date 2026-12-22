// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/send_later_dialog.dart';
import 'package:fluffychat/pages/chat_list/chat_list_view.dart';
import 'package:fluffychat/pages/chat_list/edit_merged_contact_dialog.dart';
import 'package:fluffychat/pages/chat_list/merge_contacts_dialog.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/chat_reminders.dart';
import 'package:fluffychat/utils/custom_chat_avatar.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/home_widget.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/open_log.dart';
import 'package:fluffychat/utils/phone_sms_bridge.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/utils/show_update_snackbar.dart';
import 'package:fluffychat/utils/waiting_on_me.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/network_block_dialogs.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' as sdk;
import 'package:matrix/matrix.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import '../../../utils/account_bundles.dart';
import '../../config/setting_keys.dart';
import '../../utils/message_search.dart';
import '../../utils/url_launcher.dart';
import '../../widgets/matrix.dart';

enum ActiveFilter {
  allChats,
  unread,
  waitingOnMe,
  groups,
  messages,
  archived,
  blocked,
  tag,
}

extension LocalizedActiveFilter on ActiveFilter {
  String toLocalizedString(BuildContext context) {
    switch (this) {
      case ActiveFilter.allChats:
        return L10n.of(context).all;
      case ActiveFilter.messages:
        return L10n.of(context).messages;
      case ActiveFilter.unread:
        return L10n.of(context).unread;
      case ActiveFilter.groups:
        return L10n.of(context).groups;
      case ActiveFilter.waitingOnMe:
        return 'Waiting on me';
      case ActiveFilter.archived:
        return L10n.of(context).archivedChats;
      case ActiveFilter.blocked:
        return L10n.of(context).blocked;
      case ActiveFilter.tag:
        throw 'Tags should not directly be displayed!';
    }
  }
}

class ChatList extends StatefulWidget {
  final String? activeChat;
  final String? activeSpace;
  final bool displayNavigationRail;

  const ChatList({
    super.key,
    required this.activeChat,
    this.activeSpace,
    this.displayNavigationRail = false,
  });

  @override
  ChatListController createState() => ChatListController();
}

class ChatListController extends State<ChatList>
    with TickerProviderStateMixin, RouteAware {
  StreamSubscription? _intentDataStreamSubscription;

  StreamSubscription? _intentFileStreamSubscription;

  StreamSubscription? _callEventSubscription;

  late ActiveFilter activeFilter;
  String? activeTag;

  String? _activeSpaceId;

  String? get activeSpaceId => _activeSpaceId;

  Future<void> setActiveSpace(String spaceId) async {
    await Matrix.of(context).client.getRoomById(RoomId(spaceId))!.postLoad();
    if (!mounted) return;
    if (!FluffyThemes.isColumnMode(context) &&
        !AppSettings.displayNavigationRail.value) {
      await AppSettings.displayNavigationRail.setItem(true);
    }

    setState(() {
      _activeSpaceId = spaceId;
    });
  }

  void clearActiveSpace() => setState(() {
    _activeSpaceId = null;
  });

  /// Chats rail button: also leaves the Archived/Blocked lists.
  void goToChats() {
    clearActiveSpace();
    if (activeFilter == ActiveFilter.archived ||
        activeFilter == ActiveFilter.blocked) {
      setActiveFilter(ActiveFilter.allChats, null);
    }
  }

  void goToFilter(ActiveFilter filter) {
    clearActiveSpace();
    setActiveFilter(filter, null);
  }

  Future<void> _onCallEvent(CallEvent? event) async {
    switch (event) {
      case CallEventActionCallAccept():
        _joinCallWith(event.callKitParams);
        break;
      case CallEventActionCallEnded():
        final roomId = event.callKitParams.extra?.tryGet<String>('roomId');
        if (roomId != null &&
            Matrix.of(context).activeCallRoomId.value == roomId) {
          Matrix.of(context).activeCallRoomId.value = null;
        }
        break;
      case CallEventActionCallIncoming() || CallEventActionCallStart()
          when PlatformInfos.isIOS:
        // To have audio session correctly configured on iOS:
        lk.AudioManager.instance.setEngineAvailability(.none);
        break;
      case CallEventActionCallToggleAudioSession() when PlatformInfos.isIOS:
        // To have audio session correctly configured on iOS:
        await lk.AudioManager.instance.setEngineAvailability(
          event.isActive ? .defaultAvailability : .none,
        );
        break;
      default:
        break;
    }
  }

  Future<void> onChatTap(Room room) async {
    if (room.membership == Membership.leave) {
      context.go('/rooms/archive/${room.id}');
      return;
    }

    if (room.membership == .join && room.isSpace) {
      setActiveSpace(room.id);
      return;
    }

    context.go('/rooms/${room.id}');
  }

  bool Function(Room) getRoomFilterByActiveFilter(ActiveFilter activeFilter) {
    switch (activeFilter) {
      case ActiveFilter.allChats:
        // Spaces already sit in the left rail; keep the list to chats.
        return (room) => !room.isHiddenFromInbox && !room.isSpace;
      case ActiveFilter.messages:
        return (room) =>
            !room.isHiddenFromInbox && !room.isSpace && room.isDirectChat;
      case ActiveFilter.groups:
        return (room) =>
            !room.isHiddenFromInbox && !room.isSpace && !room.isDirectChat;
      case ActiveFilter.unread:
        return (room) =>
            !room.isHiddenFromInbox && !room.isSpace && room.isUnreadOrInvited;
      case ActiveFilter.waitingOnMe:
        final now = DateTime.now();
        return (room) => !room.isHiddenFromInbox && isWaitingOnMe(room, now);
      case ActiveFilter.archived:
        return (room) => room.isInboxArchived && !room.isBlocked;
      case ActiveFilter.blocked:
        return (room) => room.isBlocked;
      case ActiveFilter.tag:
        return (room) =>
            !room.isHiddenFromInbox && room.tags.keys.contains(activeTag);
    }
  }

  List<Room> get filteredRooms => Matrix.of(context).client.rooms
      .where(
        // LJ fork: searching covers the inbox and Archived (not Blocked).
        isSearchMode && searchController.text.trim().isNotEmpty
            ? (room) => !room.isSpace && !room.isBlocked
            : getRoomFilterByActiveFilter(activeFilter),
      )
      // LJ fork: bridges make a chat for every conversation on the network,
      // even ones with no history they can show (e.g. Messenger encrypted
      // chats after a PIN reset). Hide those until a message arrives.
      .where((room) => !_isEmptyBridgedChat(room))
      .where((room) => _networkSpaceChats?.contains(room.id) ?? true)
      .toList()
      .collapseMerged();

  /// LJ fork: a network's space (made by its bridge bot, e.g. "Texts") shows
  /// as the normal chat list cut down to its chats: newest first, all of
  /// them, with the usual long-press menu. Other spaces keep the space view.
  bool get isNetworkSpaceActive => _networkSpaceChats != null;

  Set<String>? get _networkSpaceChats {
    final id = _activeSpaceId;
    if (id == null) return null;
    final space = Matrix.of(context).client.getRoomById(RoomId(id));
    final creator = space?.getState(EventTypes.RoomCreate)?.senderId;
    if (space == null ||
        creator == null ||
        !RegExp(r'^@[a-z0-9_]*bot:').hasMatch(creator)) {
      return null;
    }
    return {
      for (final c in space.spaceChildren)
        if (c.roomId != null) c.roomId!,
    };
  }

  bool _isEmptyBridgedChat(Room room) =>
      room.membership == Membership.join &&
      room.lastEvent == null &&
      room.id != activeChat &&
      ((room.states['m.bridge']?.isNotEmpty ?? false) ||
          (room.states['uk.half-shot.bridge']?.isNotEmpty ?? false));

  bool isSearchMode = false;
  Future<QueryPublicRoomsResponse>? publicRoomsResponse;
  String? searchServer;
  Timer? _coolDown;
  SearchUserDirectoryResponse? userSearchResult;
  QueryPublicRoomsResponse? roomSearchResult;
  // LJ fork: message text hits from the server search service.
  List<MessageSearchHit> messageSearchResult = [];
  bool showAllMessageHits = false;

  bool isSearching = false;
  static const String _serverStoreNamespace = 'im.fluffychat.search.server';

  Future<void> setServer() async {
    final matrix = Matrix.of(context);
    final l10n = L10n.of(context);
    final newServer = await showTextInputDialog(
      useRootNavigator: false,
      title: l10n.changeTheHomeserver,
      context: context,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
      prefixText: 'https://',
      hintText: matrix.client.homeserver?.host,
      initialText: searchServer,
      keyboardType: TextInputType.url,
      autocorrect: false,
      validator: (server) =>
          server.contains('.') == true ? null : l10n.invalidServerName,
    );
    if (newServer == null) return;
    if (!mounted) return;
    matrix.store.setString(_serverStoreNamespace, newServer);
    setState(() {
      searchServer = newServer;
    });
    _coolDown?.cancel();
    _coolDown = Timer(const Duration(milliseconds: 500), _search);
  }

  final TextEditingController searchController = TextEditingController();
  final FocusNode searchFocusNode = FocusNode();

  Future<void> _search() async {
    final client = Matrix.of(context).client;
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (!isSearching) {
      setState(() {
        isSearching = true;
      });
    }
    SearchUserDirectoryResponse? userSearchResult;
    QueryPublicRoomsResponse? roomSearchResult;
    final searchQuery = searchController.text.trim();
    final searchTimer = Stopwatch()..start();
    OpenLog.write('[Search] searching "${searchQuery.length} chars"');
    final messageHits = searchMessages(client, searchQuery).whenComplete(
      () => OpenLog.write(
        '[Search] message hits ready at ${searchTimer.elapsedMilliseconds} ms',
      ),
    );
    try {
      roomSearchResult = await client.queryPublicRooms(
        server: searchServer,
        filter: PublicRoomQueryFilter(genericSearchTerm: searchQuery),
        limit: 20,
      );

      if (searchQuery.isValidMatrixIdStrict() &&
          searchQuery.sigil == '#' &&
          roomSearchResult.chunk.any(
                (room) => room.canonicalAlias == searchQuery,
              ) ==
              false) {
        final response = await client.getRoomIdByAlias(RoomAlias(searchQuery));
        final roomId = response.roomId;
        if (roomId != null) {
          roomSearchResult.chunk.add(
            PublishedRoomsChunk(
              name: searchQuery,
              guestCanJoin: false,
              numJoinedMembers: 0,
              roomId: roomId,
              worldReadable: false,
              canonicalAlias: RoomAlias(searchQuery),
            ),
          );
        }
      }
      userSearchResult = await client.searchUserDirectory(
        searchController.text,
        limit: 20,
      );
    } catch (e, s) {
      Logs().w('Searching has crashed', e, s);
      if (!mounted) return;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(e.toLocalizedString(context))),
      );
    }
    final messageSearchResult = await messageHits;
    // Drop stale answers if the text changed while waiting.
    if (!isSearchMode || searchController.text.trim() != searchQuery) return;
    setState(() {
      isSearching = false;
      this.roomSearchResult = roomSearchResult;
      this.userSearchResult = userSearchResult;
      this.messageSearchResult = messageSearchResult;
      showAllMessageHits = false;
    });
  }

  void onSearchEnter(String text, {bool globalSearch = true}) {
    if (text.isEmpty) {
      cancelSearch(unfocus: false);
      return;
    }

    setState(() {
      isSearchMode = true;
    });
    _coolDown?.cancel();
    if (globalSearch) {
      _coolDown = Timer(const Duration(milliseconds: 500), _search);
    }
  }

  void showAllMessages() => setState(() => showAllMessageHits = true);

  void openNavrail() {
    // Desktop (column mode) has its own show/hide setting, default shown.
    final setting = FluffyThemes.isColumnMode(context)
        ? AppSettings.hideDesktopNavigationRail
        : AppSettings.displayNavigationRail;
    setState(() => setting.setItem(!setting.value));
  }

  void startSearch() {
    setState(() {
      isSearchMode = true;
    });
    searchFocusNode.requestFocus();
    _coolDown?.cancel();
    _coolDown = Timer(const Duration(milliseconds: 500), _search);
  }

  /// LJ fork: Enter in the search box opens the top matching chat.
  void openFirstSearchMatch() {
    final filter = searchController.text.trim().toLowerCase();
    if (filter.isEmpty) return;
    final l10n = MatrixLocals(L10n.of(context));
    final room = filteredRooms.firstWhereOrNull(
      (r) => r.mergedDisplayname(l10n).toLowerCase().contains(filter),
    );
    if (room == null) return;
    cancelSearch();
    onChatTap(room);
  }

  /// LJ fork: desktop shortcuts. Ctrl+K = search chats; Alt+Up/Down = the
  /// previous/next unread chat in list order.
  bool _onShortcut(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted) return false;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed && e.logicalKey == LogicalKeyboardKey.keyK) {
      startSearch();
      searchController.selection = TextSelection(
        baseOffset: 0,
        extentOffset: searchController.text.length,
      );
      return true;
    }
    if (!keys.isAltPressed) return false;
    final step = e.logicalKey == LogicalKeyboardKey.arrowDown
        ? 1
        : e.logicalKey == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    if (step == 0) return false;
    final rooms = filteredRooms;
    final from = rooms.indexWhere((r) => r.id == activeChat);
    for (var i = from + step; i >= 0 && i < rooms.length; i += step) {
      if (rooms[i].isUnreadOrInvited) {
        onChatTap(rooms[i]);
        break;
      }
    }
    return true;
  }

  void cancelSearch({bool unfocus = true}) {
    if (isSearchMode) OpenLog.write('[Search] leaving search');
    setState(() {
      searchController.clear();
      isSearchMode = false;
      roomSearchResult = userSearchResult = null;
      messageSearchResult = [];
      isSearching = false;
    });
    if (unfocus) searchFocusNode.unfocus();
  }

  BoxConstraints? snappingSheetContainerSize;

  final ScrollController scrollController = ScrollController();
  final ValueNotifier<bool> scrolledToTop = ValueNotifier(true);

  final StreamController<Client> _clientStream = StreamController.broadcast();

  Stream<Client> get clientStream => _clientStream.stream;

  void addAccountAction() => context.go('/rooms/settings/account');

  void _onScroll() {
    final newScrolledToTop = scrollController.position.pixels <= 0;
    if (newScrolledToTop != scrolledToTop.value) {
      scrolledToTop.value = newScrolledToTop;
    }
  }

  Future<void> editSpace(BuildContext context, String spaceId) async {
    await Matrix.of(context).client.getRoomById(RoomId(spaceId))!.postLoad();
    if (!context.mounted) return;
    context.push('/rooms/$spaceId/details');
  }

  // Needs to match GroupsSpacesEntry for 'separate group' checking.
  List<Room> get spaces =>
      Matrix.of(context).client.rooms.where((r) => r.isSpace).toList();

  String? get activeChat => widget.activeChat;

  /// The chat just left this list (archived, blocked, left): if it's the one
  /// open on the right, close it like Esc does.
  void _closeIfOpen(Room room) {
    final open = activeChat;
    if (!mounted || open == null) return;
    if (open == room.id ||
        room.client.mergedWith(room.id).any((r) => r.id == open)) {
      context.go('/rooms');
    }
  }

  void _processIncomingSharedMedia(List<SharedMediaFile> files) {
    files.removeWhere(
      (file) =>
          file.path.startsWith(AppConfig.deepLinkPrefix) ||
          Uri.tryParse(file.path)?.scheme == 'matrix',
    );
    if (files.isEmpty) return;

    showScaffoldDialog(
      context: context,
      builder: (context) => ShareScaffoldDialog(
        items: files.map((file) {
          if ({SharedMediaType.text, SharedMediaType.url}.contains(file.type)) {
            return TextShareItem(file.path);
          }
          return FileShareItem(
            XFile(
              file.path.replaceFirst('file://', ''),
              mimeType: file.mimeType,
            ),
          );
        }).toList(),
      ),
    );
  }

  /// LJ fork: an sms: link ("Message" in Contacts) opens that number's
  /// texts chat, creating it on the Texts network if needed.
  Future<void> _openComposeChat() async {
    final number = await LocalSms.takeCompose();
    if (number == null || !mounted) return;
    final client = Matrix.of(context).client;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        final texts = (await ChatNetwork.load(
          client,
        )).firstWhereOrNull((n) => n.api.name == PhoneSmsBridge.bridgeName);
        if (texts == null) {
          throw Exception('Connect Texts first (Settings → Networks)');
        }
        return NetworkHit(
          texts,
          name: number,
          detail: '',
          id: number,
        ).openDm(client);
      },
    );
    final roomId = result.result;
    if (roomId != null && mounted) context.go('/rooms/$roomId');
  }

  StreamSubscription? _widgetSub;

  /// LJ fork: a chat tapped on the home-screen widget.
  Future<void> _openWidgetChat() async {
    final roomId = await HomeWidget.takeRoom();
    if (roomId != null && mounted) context.go('/rooms/$roomId');
  }

  void _initReceiveSharingIntent() {
    if (!PlatformInfos.isMobile) return;

    // For sharing images coming from outside the app while the app is in the memory
    _intentFileStreamSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(_processIncomingSharedMedia, onError: print);

    // For sharing images coming from outside the app while the app is closed
    ReceiveSharingIntent.instance.getInitialMedia().then(
      _processIncomingSharedMedia,
    );

    if (PlatformInfos.isAndroid) {
      final shortcuts = FlutterShortcuts();
      shortcuts.initialize().then(
        (_) => shortcuts.listenAction((action) {
          if (!mounted) return;
          UrlLauncher(context, action).launchUrl();
        }),
      );
    }
  }

  void _joinCallWith(CallKitParams params) {
    final roomId = params.extra?.tryGet<String>('roomId');
    final clientName = params.extra?.tryGet<String>('clientName');
    if (roomId != null) {
      context.go('/rooms/$roomId?client=$clientName&action=call');
    }
  }

  StreamSubscription? _onRoomTagUpdate;

  @override
  void didUpdateWidget(covariant ChatList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeSpace != null &&
        widget.activeSpace != oldWidget.activeSpace) {
      setActiveSpace(widget.activeSpace!);
    }
  }

  @override
  void initState() {
    _initReceiveSharingIntent();
    if (LocalSms.supported) {
      LocalSms.listen();
      LocalSms.composeRequests.addListener(_openComposeChat);
      _openComposeChat();
    }
    _widgetSub = HomeWidget.listen(Matrix.of(context).client);
    HomeWidget.openRequests.addListener(_openWidgetChat);
    _openWidgetChat();
    HardwareKeyboard.instance.addHandler(_onShortcut);

    scrollController.addListener(_onScroll);
    _waitForFirstSync();
    if (PlatformInfos.isMobile) {
      _callEventSubscription = FlutterCallkitIncoming.onEvent.listen(
        _onCallEvent,
      );
      // To have audio session correctly configured on iOS:
      lk.AudioManager.instance.setAudioSessionManagementMode(
        lk.AudioSessionManagementMode.externalCallSystem,
      );
      FlutterCallkitIncoming.activeCalls().then((calls) {
        final params = calls.firstOrNull;
        if (params == null) return;
        _joinCallWith(params);
      });
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.activeSpace != null) {
        setActiveSpace(widget.activeSpace!);
      }
      if (mounted) {
        searchServer = Matrix.of(
          context,
        ).store.getString(_serverStoreNamespace);
        Matrix.of(context).backgroundPush?.setupPush(context);
        UpdateNotifier.showUpdateDialog(context);
        UpdateNotifier.showUpdateAvailableBanner(context);
      }

      // Workaround for system UI overlay style not applied on app start
      SystemChrome.setSystemUIOverlayStyle(
        Theme.of(context).appBarTheme.systemOverlayStyle!,
      );
    });

    _updateRoomTags();
    _onRoomTagUpdate = Matrix.of(context).client.onSync.stream
        .where(
          (syncUpdate) =>
              syncUpdate.rooms?.join?.values.any(
                (roomUpdate) =>
                    roomUpdate.accountData?.any(
                      (accountData) => accountData.type == 'm.tag',
                    ) ??
                    false,
              ) ??
              false,
        )
        .listen(_updateRoomTags);

    if (roomTags.containsKey(AppSettings.chatFilter.value)) {
      activeFilter = ActiveFilter.tag;
      activeTag = AppSettings.chatFilter.value;
    } else {
      activeFilter =
          ActiveFilter.values.singleWhereOrNull(
            (filter) => AppSettings.chatFilter.value == filter.name,
          ) ??
          ActiveFilter.allChats;
    }

    _processPushHelperCrashReport();

    super.initState();
  }

  @override
  void dispose() {
    LocalSms.composeRequests.removeListener(_openComposeChat);
    HomeWidget.openRequests.removeListener(_openWidgetChat);
    _widgetSub?.cancel();
    HardwareKeyboard.instance.removeHandler(_onShortcut);
    _intentDataStreamSubscription?.cancel();
    _intentFileStreamSubscription?.cancel();
    _callEventSubscription?.cancel();
    _onRoomTagUpdate?.cancel();
    scrollController.removeListener(_onScroll);
    searchController.dispose();
    searchFocusNode.dispose();
    scrollController.dispose();
    scrolledToTop.dispose();
    _clientStream.close();
    super.dispose();
  }

  void _processPushHelperCrashReport() {
    if (AppSettings.autoSendErrorReports.value != true) return;
    final store = Matrix.of(context).store;
    final report = store.getStringList(AppConfig.pushHelperCrashReportKey);
    if (report == null) return;
    store.remove(AppConfig.pushHelperCrashReportKey);
    ErrorReporter(
      context,
      'Push Helper has been crashed',
    ).onErrorCallback(report.first, StackTrace.fromString(report.last));
  }

  Future<void> chatContextAction(
    Room room,
    BuildContext posContext, [
    Room? space,
  ]) async {
    final overlay =
        Overlay.of(posContext).context.findRenderObject() as RenderBox;

    final button = posContext.findRenderObject() as RenderBox;

    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(const Offset(0, -65), ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero) + const Offset(-50, 0),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );

    final spacesWithPowerLevels = room.client.rooms
        .where(
          (space) =>
              space.isSpace &&
              space.canChangeStateEvent(EventTypes.SpaceChild) &&
              !space.spaceChildren.any((c) => c.roomId == room.id),
        )
        .toList();

    var action = await showMenu<ChatContextAction>(
      context: posContext,
      position: position,
      items: [
        if (space != null)
          PopupMenuItem(
            value: ChatContextAction.goToSpace,
            child: Row(
              mainAxisSize: .min,
              children: [
                Avatar(
                  mxContent: space.avatar,
                  size: Avatar.defaultSize / 2,
                  name: space.getLocalizedDisplayname(),
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).goToSpace(space.getLocalizedDisplayname()),
                ),
              ],
            ),
          ),
        if (room.membership == Membership.join) ...[
          PopupMenuItem(
            value: ChatContextAction.mute,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  room.pushRuleState == PushRuleState.notify
                      ? Icons.notifications_off_outlined
                      : Icons.notifications_off,
                ),
                const SizedBox(width: 12),
                Text(
                  room.pushRuleState == PushRuleState.notify
                      ? L10n.of(context).muteChat
                      : L10n.of(context).unmuteChat,
                ),
              ],
            ),
          ),
          if (PlatformInfos.isAndroid && room.isUnread)
            const PopupMenuItem(
              value: ChatContextAction.readAloud,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.volume_up_outlined),
                  SizedBox(width: 12),
                  Text('Read unread aloud'),
                ],
              ),
            ),
          if (PlatformInfos.isAndroid)
            PopupMenuItem(
              value: ChatContextAction.autoRead,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    ReadAloud.isAutoReadChat(room)
                        ? Icons.voice_over_off_outlined
                        : Icons.record_voice_over_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    ReadAloud.isAutoReadChat(room)
                        ? 'Stop auto-reading this chat'
                        : 'Auto-read this chat aloud',
                  ),
                ],
              ),
            ),
          PopupMenuItem(
            value: ChatContextAction.markUnread,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  room.markedUnread
                      ? Icons.mark_as_unread
                      : Icons.mark_as_unread_outlined,
                ),
                const SizedBox(width: 12),
                Text(
                  room.markedUnread
                      ? L10n.of(context).markAsRead
                      : L10n.of(context).markAsUnread,
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: ChatContextAction.archive,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  room.isInboxArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
                const SizedBox(width: 12),
                Text(
                  room.isInboxArchived
                      ? L10n.of(context).unarchive
                      : L10n.of(context).archive,
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: ChatContextAction.remind,
            child: Row(
              mainAxisSize: .min,
              children: [
                const Icon(Icons.alarm_outlined),
                const SizedBox(width: 12),
                Text(
                  room.remindAt == null
                      ? 'Remind me…'
                      : 'Cancel reminder (${DateFormat('E h:mm a').format(room.remindAt!)})',
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: ChatContextAction.snooze,
            child: Row(
              mainAxisSize: .min,
              children: [
                const Icon(Icons.snooze_outlined),
                const SizedBox(width: 12),
                Text(
                  room.snoozeUntil == null
                      ? 'Snooze…'
                      : 'Unsnooze (was until ${DateFormat('E h:mm a').format(room.snoozeUntil!)})',
                ),
              ],
            ),
          ),
          // LJ fork: bridged chats block on the network itself.
          if (room.canBlockUser && room.blockedHere)
            PopupMenuItem(
              value: ChatContextAction.networkUnblock,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.check_circle_outline),
                  const SizedBox(width: 12),
                  Text('Unblock'),
                ],
              ),
            ),
          if (room.canBlockUser && !room.blockedHere)
            PopupMenuItem(
              value: ChatContextAction.networkBlock,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.block),
                  const SizedBox(width: 12),
                  Text('Block'),
                ],
              ),
            ),
          if (room.canBlockUser && !room.blockedHere && room.canReportSpam)
            PopupMenuItem(
              value: ChatContextAction.networkBlockReport,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.report_outlined),
                  const SizedBox(width: 12),
                  Text('Block & report spam'),
                ],
              ),
            ),
          if (room.canDeleteChatOnNetwork)
            PopupMenuItem(
              value: ChatContextAction.deleteOnNetwork,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.delete_forever_outlined),
                  const SizedBox(width: 12),
                  Text('Delete on ${networkName(room)}'),
                ],
              ),
            ),
          if (!room.canBlockUser)
            PopupMenuItem(
              value: ChatContextAction.blockChat,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isBlocked
                        ? Icons.check_circle_outline
                        : Icons.block_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isBlocked
                        ? L10n.of(context).unblock
                        : L10n.of(context).block,
                  ),
                ],
              ),
            ),
          if (!room.isLowPriority)
            PopupMenuItem(
              value: ChatContextAction.favorite,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isFavourite ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isFavourite
                        ? L10n.of(context).unpin
                        : L10n.of(context).pin,
                  ),
                ],
              ),
            ),
        ],
        if (room.membership == Membership.join && !room.isSpace) ...[
          const PopupMenuItem(
            value: ChatContextAction.merge,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(Icons.merge_outlined),
                SizedBox(width: 12),
                Text('Merge with…'),
              ],
            ),
          ),
          const PopupMenuItem(
            value: ChatContextAction.chooseImage,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(Icons.image_outlined),
                SizedBox(width: 12),
                Text('Choose image…'),
              ],
            ),
          ),
          if (room.customAvatar != null)
            const PopupMenuItem(
              value: ChatContextAction.resetImage,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.hide_image_outlined),
                  SizedBox(width: 12),
                  Text('Reset image'),
                ],
              ),
            ),
          if (room.isDirectChat || room.client.mergedWith(room.id).isNotEmpty)
            const PopupMenuItem(
              value: ChatContextAction.editMerged,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.contact_page_outlined),
                  SizedBox(width: 12),
                  Text('Edit contact…'),
                ],
              ),
            ),
        ],
        PopupMenuItem(
          value: ChatContextAction.leave,
          child: Row(
            mainAxisSize: .min,
            children: [
              Icon(
                Icons.delete_outlined,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 12),
              Text(
                room.membership == Membership.invite
                    ? L10n.of(context).delete
                    : L10n.of(context).leave,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
        if (room.membership == Membership.invite)
          PopupMenuItem(
            value: ChatContextAction.block,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(
                  Icons.block_outlined,
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
                const SizedBox(width: 12),
                Text(
                  L10n.of(context).block,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ],
            ),
          ),
        if (room.membership == Membership.join)
          PopupMenuItem(
            value: ChatContextAction.showMore,
            child: Row(
              mainAxisSize: .min,
              children: [
                Icon(Icons.adaptive.more_outlined),
                const SizedBox(width: 12),
                Text(L10n.of(context).more),
              ],
            ),
          ),
      ],
    );
    if (!posContext.mounted || !mounted) return;
    if (action == ChatContextAction.showMore) {
      action = await showMenu<ChatContextAction>(
        context: posContext,
        position: position,
        items: [
          if (!room.isFavourite)
            PopupMenuItem(
              value: ChatContextAction.lowPriority,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(
                    room.isLowPriority
                        ? Icons.low_priority
                        : Icons.low_priority_outlined,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    room.isLowPriority
                        ? L10n.of(context).unsetLowPriority
                        : L10n.of(context).setLowPriority,
                  ),
                ],
              ),
            ),
          if (activeTag == null)
            PopupMenuItem(
              value: ChatContextAction.addTag,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.bookmark_add_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).addTag),
                ],
              ),
            )
          else
            PopupMenuItem(
              value: ChatContextAction.removeTag,
              child: Row(
                mainAxisSize: .min,
                children: [
                  Icon(Icons.bookmark_remove_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).removeTag),
                ],
              ),
            ),
          if (spacesWithPowerLevels.isNotEmpty)
            PopupMenuItem(
              value: ChatContextAction.addToSpace,
              child: Row(
                mainAxisSize: .min,
                children: [
                  const Icon(Icons.group_work_outlined),
                  const SizedBox(width: 12),
                  Text(L10n.of(context).addToSpace),
                ],
              ),
            ),
        ],
      );
    }

    if (action == null) return;
    if (!mounted) return;
    return runChatAction(room, action, space);
  }

  /// LJ fork: one chat-list action, from the long-press menu or a swipe button.
  Future<void> runChatAction(
    Room room,
    ChatContextAction action, [
    Room? space,
  ]) async {
    // LJ fork: a merged contact is one row; list actions apply to every room
    // in it, or a sibling network's room just takes the row's place.
    final group = [room, ...room.client.mergedWith(room.id)];
    Future<void> forAll(Future<void> Function(Room r) f) =>
        Future.wait(group.map(f));

    switch (action) {
      case ChatContextAction.goToSpace:
        setActiveSpace(space!.id);
        return;
      case ChatContextAction.favorite:
        await showFutureLoadingDialog(
          context: context,
          future: () => forAll((r) => r.setFavourite(!room.isFavourite)),
        );
        return;
      case ChatContextAction.autoRead:
        await ReadAloud.setAutoRead(group, !ReadAloud.isAutoReadChat(room));
        setState(() {});
        return;
      case ChatContextAction.readAloud:
        await ReadAloud.readUnread(context, group);
        return;
      case ChatContextAction.markUnread:
        await showFutureLoadingDialog(
          context: context,
          future: () => forAll((r) => r.markUnread(!room.markedUnread)),
        );
        return;
      case ChatContextAction.mute:
        await showFutureLoadingDialog(
          context: context,
          future: () => forAll(
            (r) => r.setPushRuleState(
              room.pushRuleState == PushRuleState.notify
                  ? PushRuleState.mentionsOnly
                  : PushRuleState.notify,
            ),
          ),
        );
        return;
      case ChatContextAction.block:
        final inviteEvent = await room.requestUser(room.client.userID!);
        if (!mounted) return;
        context.go(
          '/rooms/settings/security/ignorelist',
          extra: inviteEvent?.senderId,
        );
      case ChatContextAction.archive:
        final result = await showFutureLoadingDialog(
          context: context,
          future: () =>
              forAll((r) => r.setInboxArchived(!room.isInboxArchived)),
        );
        if (result.error == null) _closeIfOpen(room);
        return;
      case ChatContextAction.snooze:
        DateTime? until;
        if (room.snoozeUntil == null) {
          until = await showSendLaterDialog(
            context,
            title: 'Snooze until',
            icon: Icons.snooze_outlined,
            note: 'Archived until then, then back as unread.',
          );
          if (until == null || !mounted) return;
        }
        final result = await showFutureLoadingDialog(
          context: context,
          future: () => forAll(
            (r) => r.setInboxArchived(until != null, snoozeUntil: until),
          ),
        );
        if (result.error == null && until != null) _closeIfOpen(room);
        return;
      case ChatContextAction.remind:
        DateTime? at;
        if (room.remindAt == null) {
          at = await showSendLaterDialog(
            context,
            title: 'Remind me',
            icon: Icons.alarm_outlined,
            note: 'The chat stays where it is; you get a notification.',
          );
          if (at == null || !mounted) return;
        }
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setReminder(at),
        );
        return;
      case ChatContextAction.networkBlock:
      case ChatContextAction.networkBlockReport:
      case ChatContextAction.networkUnblock:
        await confirmNetworkBlock(
          context,
          room,
          block: action != ChatContextAction.networkUnblock,
          report: action == ChatContextAction.networkBlockReport,
        );
        return;
      case ChatContextAction.deleteOnNetwork:
        if (await confirmDeleteOnNetwork(context, room)) _closeIfOpen(room);
        return;
      case ChatContextAction.blockChat:
        final result = await showFutureLoadingDialog(
          context: context,
          future: () => forAll((r) => r.setBlocked(!room.isBlocked)),
        );
        if (result.error == null) _closeIfOpen(room);
        return;
      case ChatContextAction.leave:
        final confirmed = await showOkCancelAlertDialog(
          context: context,
          title: L10n.of(context).areYouSure,
          message: L10n.of(context).archiveRoomDescription,
          okLabel: L10n.of(context).leave,
          cancelLabel: L10n.of(context).cancel,
          isDestructive: true,
        );
        if (confirmed == OkCancelResult.cancel) return;
        if (!mounted) return;

        final result = await showFutureLoadingDialog(
          context: context,
          future: room.leave,
        );
        if (result.error == null) _closeIfOpen(room);
        return;
      case ChatContextAction.addToSpace:
        final spacesWithPowerLevels = room.client.rooms.where(
          (space) =>
              space.isSpace &&
              space.canChangeStateEvent(EventTypes.SpaceChild) &&
              !space.spaceChildren.any((c) => c.roomId == room.id),
        );
        final space = await showModalActionPopup(
          context: context,
          title: L10n.of(context).space,
          actions: spacesWithPowerLevels
              .map(
                (space) => AdaptiveModalAction(
                  value: space,
                  label: space.getLocalizedDisplayname(
                    MatrixLocals(L10n.of(context)),
                  ),
                ),
              )
              .toList(),
        );
        if (space == null) return;
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => space.setSpaceChild(room.id),
        );
      case ChatContextAction.lowPriority:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setLowPriority(!room.isLowPriority),
        );
        return;
      case ChatContextAction.addTag:
        final existingTags = List.of(roomTags.keys);
        existingTags.removeWhere(room.tags.containsKey);
        String? tag;
        if (existingTags.isNotEmpty) {
          tag = await showModalActionPopup<String?>(
            context: context,
            actions: [
              ...existingTags.map((tag) {
                final displayTag = tag.replaceFirst('u.', '');
                return AdaptiveModalAction(
                  label: displayTag,
                  value: displayTag,
                );
              }),
              AdaptiveModalAction(
                label: L10n.of(context).createNewTag,
                value: null,
              ),
            ],
          );
          if (!mounted) return;
        }
        tag ??= await showTextInputDialog(
          context: context,
          title: L10n.of(context).addTag,
          hintText: L10n.of(context).tagName,
        );
        final newTag = tag;
        if (!mounted) return;
        if (newTag == null) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => room.addTag('u.$newTag'),
        );
        return;
      case ChatContextAction.removeTag:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.removeTag(activeTag!),
        );
        return;
      case ChatContextAction.merge:
        final others = await showMergeContactsDialog(context, room);
        if (others == null || !mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => room.client.mergeRooms(room.id, others),
        );
        return;
      case ChatContextAction.chooseImage:
        // Merged contact: offer the merged chats' own pictures too.
        final withPictures = [
          room,
          ...room.client.mergedWith(room.id),
        ].where((r) => r.avatar != null).toList();
        if (room.client.mergedWith(room.id).isNotEmpty &&
            withPictures.isNotEmpty) {
          final l10n = MatrixLocals(L10n.of(context));
          // Room id of the picture to use; '' means pick a file.
          final source = await showModalActionPopup<String>(
            context: context,
            title: 'Choose image',
            actions: [
              for (final r in withPictures)
                AdaptiveModalAction(
                  value: r.id,
                  label:
                      '${r.getLocalizedDisplayname(l10n)} · '
                      '${r.bridgeProtocolName ?? 'Matrix'} picture',
                ),
              AdaptiveModalAction(value: '', label: 'From your computer…'),
            ],
          );
          if (source == null || !mounted) return;
          if (source.isNotEmpty) {
            final avatar = withPictures
                .firstWhere((r) => r.id == source)
                .avatar;
            await showFutureLoadingDialog(
              context: context,
              future: () => room.setCustomAvatar(avatar),
            );
            return;
          }
        }
        final picked = (await selectFiles(
          context,
          type: FileType.image,
        )).firstOrNull;
        if (picked == null || !mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () async {
            final mxc = await room.client.uploadContent(
              await picked.readAsBytes(),
              filename: picked.name,
              contentType: picked.mimeType,
            );
            await room.setCustomAvatar(mxc);
          },
        );
        return;
      case ChatContextAction.resetImage:
        await showFutureLoadingDialog(
          context: context,
          future: () => room.setCustomAvatar(null),
        );
        return;
      case ChatContextAction.editMerged:
        await showEditMergedContactDialog(context, room);
        return;
      case ChatContextAction.showMore:
        throw ('Should not be handled!');
    }
  }

  Map<String, int> roomTags = {};

  void _updateRoomTags([_]) {
    roomTags.clear();
    for (final room in Matrix.of(context).client.rooms) {
      for (final tag in room.tags.keys) {
        if (tag.startsWith('u.')) roomTags[tag] = (roomTags[tag] ?? 0) + 1;
      }
    }
    setState(() {
      if (activeTag != null && !roomTags.keys.contains(activeTag)) {
        activeTag = null;
        activeFilter = ActiveFilter.allChats;
      }
    });
  }

  Future<void> setStatus() async {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final currentPresence = await client.fetchCurrentPresence(client.userID!);
    if (!mounted) return;
    final input = await showTextInputDialog(
      useRootNavigator: false,
      context: context,
      title: l10n.setStatus,
      message: l10n.leaveEmptyToClearStatus,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
      hintText: l10n.statusExampleMessage,
      maxLines: 6,
      minLines: 1,
      maxLength: 255,
      initialText: currentPresence.statusMsg,
    );
    if (input == null) return;
    if (!mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => client.setPresence(
        client.userID!,
        PresenceType.online,
        statusMsg: input,
      ),
    );
  }

  bool waitForFirstSync = false;

  Future<void> _waitForFirstSync() async {
    final router = GoRouter.of(context);
    final client = Matrix.of(context).client;
    await client.roomsLoading;
    await client.accountDataLoading;
    await client.userDeviceKeysLoading;
    if (client.prevBatch == null) {
      await client.onSyncStatus.stream.firstWhere(
        (status) => status.status == SyncStatus.finished,
      );

      if (!mounted) return;
      setState(() {
        waitForFirstSync = true;
      });
    }
    if (!mounted) return;
    setState(() {
      waitForFirstSync = true;
    });

    // LJ fork: repair chats whose stored last message is an edit of an old
    // message (bridge MMS media fill-ins), so they sort by real activity.
    for (final room in client.rooms.toList()) {
      if (room.lastEvent?.relationshipType == RelationshipTypes.edit ||
          room.lastEvent?.type == EventTypes.refreshingLastEvent) {
        room.refreshLastEvent().catchError((_) => null);
      }
    }

    if (client.userDeviceKeys[client.userID!]?.deviceKeys.values.any(
          (device) => !device.verified && !device.blocked,
        ) ??
        false) {
      late final ScaffoldFeatureController controller;
      final theme = Theme.of(context);
      controller = ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 15),
          showCloseIcon: true,
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            L10n.of(context).oneOfYourDevicesIsNotVerified,
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          action: SnackBarAction(
            onPressed: () {
              controller.close();
              router.go('/rooms/settings/devices');
            },
            textColor: theme.colorScheme.onErrorContainer,
            label: L10n.of(context).settings,
          ),
        ),
      );
    }
  }

  void setActiveFilter(ActiveFilter filter, String? tag) {
    if (filter == ActiveFilter.tag && tag == null) {
      throw ('Must set a tag when setting filter to tags!');
    }
    setState(() {
      activeTag = tag;
      activeFilter = filter;
    });
    AppSettings.chatFilter.setItem(
      filter == ActiveFilter.tag ? tag! : filter.name,
    );
  }

  void setActiveClient(Client client) {
    context.go('/rooms');
    setState(() {
      activeFilter = ActiveFilter.allChats;
      _activeSpaceId = null;
      Matrix.of(context).setActiveClient(client);
    });
    _clientStream.add(client);
  }

  void setActiveBundle(String bundle) {
    context.go('/rooms');
    setState(() {
      _activeSpaceId = null;
      Matrix.of(context).activeBundle = bundle;
      if (!Matrix.of(
        context,
      ).currentBundle!.any((client) => client == Matrix.of(context).client)) {
        Matrix.of(
          context,
        ).setActiveClient(Matrix.of(context).currentBundle!.first);
      }
    });
  }

  Future<void> editBundlesForAccount(
    String? userId,
    String? activeBundle,
  ) async {
    final l10n = L10n.of(context);
    final client = Matrix.of(
      context,
    ).widget.clients[Matrix.of(context).getClientIndexByMatrixId(userId!)];
    final action = await showModalActionPopup<EditBundleAction>(
      context: context,
      title: L10n.of(context).editBundlesForAccount,
      cancelLabel: L10n.of(context).cancel,
      actions: [
        AdaptiveModalAction(
          value: EditBundleAction.addToBundle,
          label: L10n.of(context).addToBundle,
        ),
        if (activeBundle != client.userID)
          AdaptiveModalAction(
            value: EditBundleAction.removeFromBundle,
            label: L10n.of(context).removeFromBundle,
          ),
      ],
    );
    if (action == null) return;
    switch (action) {
      case EditBundleAction.addToBundle:
        if (!mounted) return;
        final bundle = await showTextInputDialog(
          context: context,
          title: l10n.bundleName,
          hintText: l10n.bundleName,
        );
        if (bundle == null || bundle.isEmpty || bundle.isEmpty) return;
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => client.setAccountBundle(bundle),
        );
        break;
      case EditBundleAction.removeFromBundle:
        if (!mounted) return;
        await showFutureLoadingDialog(
          context: context,
          future: () => client.removeFromAccountBundle(activeBundle!),
        );
    }
  }

  bool get displayBundles =>
      Matrix.of(context).hasComplexBundles &&
      Matrix.of(context).accountBundles.keys.length > 1;

  String? get secureActiveBundle {
    if (Matrix.of(context).activeBundle == null ||
        !Matrix.of(
          context,
        ).accountBundles.keys.contains(Matrix.of(context).activeBundle)) {
      return Matrix.of(context).accountBundles.keys.first;
    }
    return Matrix.of(context).activeBundle;
  }

  void resetActiveBundle() {
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      setState(() {
        Matrix.of(context).activeBundle = null;
      });
    });
  }

  @override
  Widget build(BuildContext context) => ChatListView(this);

  Future<void> dehydrate() => Matrix.of(context).dehydrateAction(context);
}

enum EditBundleAction { addToBundle, removeFromBundle }

enum ChatContextAction {
  goToSpace,
  favorite,
  lowPriority,
  addTag,
  removeTag,
  markUnread,
  mute,
  leave,
  addToSpace,
  block,
  archive,
  snooze,
  remind,
  blockChat,
  networkBlock,
  networkBlockReport,
  networkUnblock,
  deleteOnNetwork,
  merge,
  chooseImage,
  resetImage,
  editMerged,
  readAloud,
  autoRead,
  showMore,
}
