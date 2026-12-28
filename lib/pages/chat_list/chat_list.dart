// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:cross_file/cross_file.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/chat_list_view.dart';
import 'package:fluffychat/pages/chat_list/recent_searches.dart';
import 'package:fluffychat/pages/new_private_chat/network_search.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/group_member_search.dart';
import 'package:fluffychat/utils/home_widget.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/open_log.dart';
import 'package:fluffychat/utils/phone_sms_bridge.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_hide_extension.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/utils/show_update_snackbar.dart';
import 'package:fluffychat/utils/waiting_on_me.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/chat_actions.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:go_router/go_router.dart';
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
        return 'Individual';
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
    saveSearch();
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

  List<Room> get filteredRooms {
    final networkChats = _networkSpaceChats; // once, not for every chat
    return Matrix.of(context).client.rooms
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
        .where((room) => networkChats?.contains(room.id) ?? true)
        .toList()
        .collapseMerged();
  }

  /// LJ fork: a network's space (made by its bridge bot, e.g. "Texts") shows
  /// as the normal chat list cut down to its chats: newest first, all of
  /// them, with the usual long-press menu. Other spaces keep the space view.
  bool get isNetworkSpaceActive => _networkSpaceChats != null;

  /// Whether [room] belongs in the network view that is open (always true
  /// outside one).
  bool isInActiveNetwork(Room room) =>
      _networkSpaceChats?.contains(room.id) ?? true;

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
  bool _groupMembersRequested = false; // once per search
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
    if (!_groupMembersRequested && searchQuery.isNotEmpty) {
      _groupMembersRequested = true;
      unawaited(
        client.loadGroupMembers(() {
          if (mounted && isSearchMode) setState(() {});
        }),
      );
    }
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

  /// LJ fork: remember this search. Only once a result is opened or Enter is
  /// pressed, as it searches while typing.
  void saveSearch() {
    if (isSearchMode) unawaited(RecentSearches.add(searchController.text));
  }

  bool get showRecentSearches =>
      searchFocusNode.hasFocus &&
      searchController.text.isEmpty &&
      RecentSearches.all.isNotEmpty;

  void pickRecentSearch(String search) {
    searchController.value = TextEditingValue(
      text: search,
      selection: TextSelection.collapsed(offset: search.length),
    );
    onSearchEnter(search);
  }

  void _onSearchFocus() => redraw();

  /// LJ fork: for a change kept on this device only, which no sync announces.
  void redraw() {
    if (mounted) setState(() {});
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
    saveSearch();
    final l10n = MatrixLocals(L10n.of(context));
    final room = Matrix.of(
      context,
    ).client.searchChats(filteredRooms, filter, l10n).firstOrNull;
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
      _groupMembersRequested = false;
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
    searchFocusNode.addListener(_onSearchFocus);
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
    searchFocusNode.removeListener(_onSearchFocus);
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

    final picked = await showMenu<ChatContextAction>(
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
        ...chatListMenuItems(context, room),
      ],
    );
    if (picked == null || !posContext.mounted) return;
    final action = await openChatSubmenu(
      posContext,
      room,
      picked,
      position,
      activeTag: activeTag,
    );
    if (action == null) return;
    if (!mounted) return;
    return runChatAction(room, action, space);
  }

  /// LJ fork: one chat-list action, from the long-press menu or a swipe button.
  Future<void> runChatAction(
    Room room,
    ChatContextAction action, [
    Room? space,
    VoidCallback? onGone,
  ]) async {
    if (action == ChatContextAction.goToSpace) {
      return setActiveSpace(space!.id);
    }
    await performChatAction(
      context,
      room,
      action,
      activeTag: activeTag,
      onGone: () {
        onGone?.call();
        _closeIfOpen(room);
      },
    );
    if (mounted) setState(() {});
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
