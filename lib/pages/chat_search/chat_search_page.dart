// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat_search/chat_search_view.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/message_search.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class ChatSearchPage extends StatefulWidget {
  final String roomId;
  const ChatSearchPage({required this.roomId, super.key});

  @override
  ChatSearchController createState() => ChatSearchController();
}

class ChatSearchController extends State<ChatSearchPage>
    with SingleTickerProviderStateMixin {
  Room? get room =>
      Matrix.of(context).client.getRoomById(RoomId(widget.roomId));

  final TextEditingController searchController = TextEditingController();
  late final TabController tabController;

  final List<Event> messages = [];
  final List<Event> images = [];
  final List<Event> files = [];
  final List<Event> links = [];
  bool messagesEndReached = false;
  bool imagesEndReached = false;
  bool filesEndReached = false;
  bool linksEndReached = false;
  bool isLoading = false;
  DateTime? searchedUntil;

  /// LJ fork: a merged contact searches all of its chats (networks).
  List<Room> get _rooms => [
    ?room,
    ...Matrix.of(context).client.mergedWith(widget.roomId),
  ];

  /// Per tab: each room's next batch; a room is dropped once it's done.
  final _next = <int, Map<String, String?>>{};

  void restartSearch() {
    setState(() {
      messages.clear();
      images.clear();
      files.clear();
      links.clear();
      _next.clear();
      searchedUntil = null;
      messagesEndReached = imagesEndReached = filesEndReached =
          linksEndReached = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
      startSearch();
    });
  }

  /// One more page from every chat not yet searched to the start.
  Future<bool> _searchAll(
    int tab,
    List<Event> into,
    bool Function(Event) match,
  ) async {
    final next = _next[tab] ??= {for (final r in _rooms) r.id: null};
    setState(() => isLoading = true);
    final results = await Future.wait([
      for (final r in _rooms.where((r) => next.containsKey(r.id)))
        r
            .searchEvents(searchFunc: match, nextBatch: next[r.id])
            .then((res) => (room: r, res: res)),
    ]);
    DateTime? until;
    for (final (:room, :res) in results) {
      into.addAll(res.events);
      if (res.nextBatch == null) {
        next.remove(room.id);
      } else {
        next[room.id] = res.nextBatch;
      }
      final u = res.searchedUntil;
      if (u != null && (until == null || u.isAfter(until))) until = u;
    }
    if (!mounted) return true;
    setState(() {
      into.sort((a, b) => b.originServerTs.compareTo(a.originServerTs));
      isLoading = false;
      searchedUntil = until;
    });
    return next.isEmpty;
  }

  Future<void> startSearch() async {
    switch (tabController.index) {
      case 0:
        final searchQuery = searchController.text.trim().toLowerCase();
        if (searchQuery.isEmpty) return;
        messagesEndReached = await _searchAll(
          0,
          messages,
          (event) => event.body.toLowerCase().contains(searchQuery),
        );
        return;
      case 1:
        imagesEndReached = await _searchAll(
          1,
          images,
          (event) => {
            MessageTypes.Image,
            MessageTypes.Video,
          }.contains(event.messageType),
        );
        return;
      case 2:
        filesEndReached = await _searchAll(
          2,
          files,
          (event) =>
              event.messageType == MessageTypes.File ||
              (event.messageType == MessageTypes.Audio &&
                  !event.content.containsKey('org.matrix.msc3245.voice')),
        );
        return;
      case 3:
        linksEndReached = await _searchAll(
          3,
          links,
          (event) =>
              event.messageType == MessageTypes.Text &&
              looksLikeLink(event.body),
        );
        return;
      default:
        return;
    }
  }

  void _onTabChanged() {
    // TabController notifies during and after the animation.
    if (tabController.indexIsChanging) return;
    switch (tabController.index) {
      case 1:
      case 2:
      case 3:
        // Already loaded: switching back doesn't add the same page again.
        if (!_next.containsKey(tabController.index)) startSearch();
        break;
      case 0:
      default:
        restartSearch();
        break;
    }
  }

  @override
  void initState() {
    super.initState();
    tabController = TabController(initialIndex: 0, length: 4, vsync: this);
    tabController.addListener(_onTabChanged);
  }

  @override
  void dispose() {
    tabController.removeListener(_onTabChanged);
    searchController.dispose();
    tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ChatSearchView(this);
}
