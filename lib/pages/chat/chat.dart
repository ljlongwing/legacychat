// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat_view.dart';
import 'package:fluffychat/pages/chat/event_info_dialog.dart';
import 'package:fluffychat/pages/chat/events/message_copy_menu.dart';
import 'package:fluffychat/pages/chat/gif_picker.dart';
import 'package:fluffychat/pages/chat/input_bar.dart';
import 'package:fluffychat/pages/chat/send_later_dialog.dart';
import 'package:fluffychat/pages/chat/start_poll_bottom_sheet.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/pages/chat/utils/web_file_to_x_file.dart';
import 'package:fluffychat/pages/chat_details/chat_details.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/ai_assist.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/bridge_chat_actions.dart';
import 'package:fluffychat/utils/draft_sync.dart';
import 'package:fluffychat/utils/emoticons.dart';
import 'package:fluffychat/utils/error_reporter.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/utils/hidden_messages.dart';
import 'package:fluffychat/utils/highlight_terms.dart';
import 'package:fluffychat/utils/legacy_options.dart';
import 'package:fluffychat/utils/local_sms.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/ogg_opus_remuxer.dart';
import 'package:fluffychat/utils/open_log.dart';
import 'package:fluffychat/utils/other_party_can_receive.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/read_aloud.dart';
import 'package:fluffychat/utils/saved_messages.dart';
import 'package:fluffychat/utils/scheduled_messages.dart';
import 'package:fluffychat/utils/show_scaffold_dialog.dart';
import 'package:fluffychat/utils/snippets.dart';
import 'package:fluffychat/utils/unknown_senders.dart';
import 'package:fluffychat/utils/user_idle.dart'
    if (dart.library.js_interop) 'package:fluffychat/utils/web_stubs.dart';
import 'package:fluffychat/utils/user_present.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:mime/mime.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:scroll_to_index/scroll_to_index.dart';
import 'package:universal_html/universal_html.dart' as web;

import '../../utils/account_bundles.dart';
import '../../utils/localized_exception_extension.dart';
import 'send_file_dialog.dart';
import 'send_location_dialog.dart';

class ChatPage extends StatelessWidget {
  final String roomId;
  final List<ShareItem>? shareItems;
  final String? eventId;
  final Timeline? timeline;
  final String? action;
  final String? highlight;

  const ChatPage({
    super.key,
    required this.roomId,
    this.eventId,
    this.shareItems,
    this.timeline,
    this.action,
    this.highlight,
  });

  @override
  Widget build(BuildContext context) {
    final room =
        timeline?.room ?? Matrix.of(context).client.getRoomById(RoomId(roomId));
    if (room == null) {
      return Scaffold(
        appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
          ),
        ),
      );
    }

    return ChatPageWithRoom(
      key: Key('chat_page_${roomId}_${eventId}_$action'),
      room: room,
      shareItems: shareItems,
      eventId: eventId,
      timeline: timeline,
      action: action,
      highlight: highlight,
    );
  }
}

class ChatPageWithRoom extends StatefulWidget {
  final Room room;
  final List<ShareItem>? shareItems;
  final String? eventId;
  final Timeline? timeline;
  final String? action;

  /// Search text whose words get highlighted in the jumped-to message.
  final String? highlight;

  const ChatPageWithRoom({
    super.key,
    required this.room,
    this.shareItems,
    this.eventId,
    this.timeline,
    this.action,
    this.highlight,
  });

  @override
  ChatController createState() => ChatController();
}

class ChatController extends State<ChatPageWithRoom>
    with WidgetsBindingObserver {
  Room get room => sendingClient.getRoomById(roomId) ?? widget.room;

  /// LJ fork: in a merged chat a reply goes to the room (network) of the
  /// message it answers, not to whichever of the merged rooms is open.
  Room get replyTarget => replyEvent?.room ?? room;

  late Client sendingClient;

  Timeline? timeline;

  EventId? activeThreadId;

  late final Set<String> bigEmojis;

  late final String readMarkerEventId;

  /// LJ fork: set once a merged chat has switched to another of its networks.
  RoomId? _networkRoomId;

  RoomId get roomId => _networkRoomId ?? widget.room.id;

  final AutoScrollController scrollController = AutoScrollController();

  late final FocusNode inputFocus;

  // LJ fork: selection mode hides the input row, which drops keyboard focus;
  // this keeps Escape working while messages are selected.
  final FocusNode pageFocus = FocusNode(debugLabel: 'chat page');
  final suggestionState = SuggestionState();

  Timer? typingCoolDown;
  Timer? typingTimeout;
  bool currentlyTyping = false;
  bool dragging = false;

  final GlobalKey inputBarKey = GlobalKey();

  void onDragEntered(_) => setState(() => dragging = true);

  void onDragExited(_) => setState(() => dragging = false);

  Future<void> onDragDone(DropDoneDetails details) async {
    setState(() => dragging = false);
    if (details.files.isEmpty) return;

    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: details.files,
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  bool get canSaveSelectedEvent =>
      selectedEvents.length == 1 &&
      {
        MessageTypes.Video,
        MessageTypes.Image,
        MessageTypes.Sticker,
        MessageTypes.Audio,
        MessageTypes.File,
      }.contains(selectedEvents.single.messageType);

  void saveSelectedEvent(BuildContext context) =>
      selectedEvents.single.saveFile(context);

  List<Event> selectedEvents = [];

  /// Message under the last right-click, with that click's timestamp.
  ({Event event, Duration at})? rightClickedEvent;
  Duration? lastRightClickAt;

  final Set<String> unfolded = {};

  Event? replyEvent;

  Event? editEvent;

  bool _scrolledUp = false;

  bool get showScrollDownButton =>
      _scrolledUp || timeline?.allowNewEvent == false;

  bool get selectMode => selectedEvents.isNotEmpty;

  final int _loadHistoryCount = 100;

  String pendingText = '';

  bool showEmojiPicker = false;

  EventId? get threadLastEventId {
    final threadId = activeThreadId;
    if (threadId == null) return null;
    return timeline?.events
        .filterByVisibleInGui(threadId: threadId)
        .firstOrNull
        ?.eventId;
  }

  void enterThread(EventId eventId) => setState(() {
    activeThreadId = eventId;
    selectedEvents.clear();
  });

  void closeThread() => setState(() {
    activeThreadId = null;
    selectedEvents.clear();
  });

  Future<void> recreateChat() async {
    final room = this.room;
    final userId = room.directChatMatrixID;
    if (userId == null) {
      throw Exception(
        'Try to recreate a room with is not a DM room. This should not be possible from the UI!',
      );
    }
    await showFutureLoadingDialog(
      context: context,
      future: () => room.invite(userId),
    );
  }

  Future<void> joinChat() async {
    final success = await showFutureLoadingDialog(
      context: context,
      future: () async {
        await room.join(waitForSync: true);
      },
    );
    if (!mounted) return;
    if (success.error != null) return;
    if (room.isSpace) {
      context.go('/rooms?spaceId=${room.id}');
      return;
    }
    await _tryLoadTimeline();
  }

  Future<void> leaveChat() async {
    if (room.membership == .invite) {
      final blockConsent = await showOkCancelAlertDialog(
        context: context,
        title: L10n.of(context).declineInvitation,
        message: L10n.of(context).doYouAlsoWantToBlock,
        cancelLabel: L10n.of(context).decline,
        okLabel: L10n.of(context).declineAndBlock,
        isDestructive: true,
      );
      if (blockConsent == null) return;
      if (!mounted) return;
      if (blockConsent == .ok) {
        final inviteEvent = room.getState(
          EventTypes.RoomMember,
          room.client.userID!,
        );
        context.go(
          '/rooms/settings/security/ignorelist',
          extra: inviteEvent?.senderId,
        );
        return;
      }
    }
    final success = await showFutureLoadingDialog(
      context: context,
      future: room.leave,
    );
    if (!mounted) return;
    if (success.error != null) return;
    context.go('/rooms');
  }

  Future<void> requestHistory([_]) async {
    Logs().v('Requesting history...');
    await Future.wait([
      for (final t in [?timeline, ...mergedTimelines])
        if (t.canRequestHistory && !t.isRequestingHistory)
          t.requestHistory(historyCount: _loadHistoryCount),
    ]);
  }

  /// LJ fork: timelines of the chats merged with this one (same person on
  /// other networks). Their events are shown interleaved with this room's.
  List<Timeline> mergedTimelines = [];

  bool get isMerged => mergedTimelines.isNotEmpty && activeThreadId == null;

  Timeline timelineOf(Event event) =>
      mergedTimelines.firstWhereOrNull((t) => t.room.id == event.roomId) ??
      timeline!;

  bool get canRequestHistory => isMerged
      ? [timeline!, ...mergedTimelines].any((t) => t.canRequestHistory)
      : timeline!.canRequestHistory;

  bool get isRequestingHistory => isMerged
      ? [timeline!, ...mergedTimelines].any((t) => t.isRequestingHistory)
      : timeline!.isRequestingHistory;

  /// LJ fork: texts from the phone's SMS store per SMS room (offline texts).
  Map<String, List<LocalText>> _localTexts = {};

  /// Google Messages rewrites the SMS store often (status, read flags):
  /// one refresh per burst of changes.
  Timer? _smsChangeDebounce;
  void _onSmsChange() {
    _smsChangeDebounce?.cancel();
    _smsChangeDebounce = Timer(const Duration(seconds: 1), _refreshLocalSms);
  }

  /// Group members are fetched from the server once per chat screen, not on
  /// every SMS change; offline it fails and the local list is used.
  final Set<String> _smsMembersRequested = {};

  Future<void> _refreshLocalSms() async {
    final timeline = this.timeline;
    if (!LocalSms.enabled || timeline == null) return;
    final smsTimelines = [
      timeline,
      ...mergedTimelines,
    ].where((t) => t.room.isSmsRoom).toList();
    if (smsTimelines.isEmpty) return;
    final watch = Stopwatch()..start();
    try {
      final texts = await LocalSms.query(
        DateTime.now().subtract(const Duration(days: 3)),
      );
      final own = await LocalSms.ownNumbers();
      final result = <String, List<LocalText>>{};
      for (final t in smsTimelines) {
        if (!t.room.isDirectChat && _smsMembersRequested.add(t.room.id)) {
          try {
            await t.room.requestParticipants([
              Membership.join,
              Membership.invite,
            ]);
          } catch (e) {
            Logs().w('Offline texts: members of ${t.room.id} not loaded', e);
          }
        }
        final numbers = t.room.smsNumbers.keys.toSet();
        result[t.room.id] = texts
            .where((x) => textBelongsTo(numbers, x.addresses, own))
            .toList();
      }
      if (!mounted) return;
      setState(() => _localTexts = result);
      Logs().i(
        '[ChatOpen] ${room.id} offline texts: ${texts.length} on phone, '
        '${result.values.fold(0, (n, l) => n + l.length)} here, '
        '${watch.elapsedMilliseconds} ms',
      );
      await LocalSms.cacheNames(room.client);
    } catch (e, s) {
      Logs().w('Offline texts unavailable', e, s);
    }
  }

  /// The events the chat shows, newest first, plus phone texts the bridge
  /// hasn't delivered yet.
  List<Event> visibleEvents({String? exceptionEventId}) {
    final events = _visibleMatrixEvents(exceptionEventId: exceptionEventId);
    if (_localTexts.isEmpty || activeThreadId != null) return events;
    final oldestShown = events.lastOrNull?.originServerTs;
    final me = room.client.userID;
    final local = <Event>[
      for (final t in [timeline!, ...mergedTimelines])
        for (final x in unmatchedTexts(
          _localTexts[t.room.id] ?? const [],
          [
            for (final e in t.events)
              if (e.type == EventTypes.Message)
                (body: e.body, fromMe: e.senderId == me, ts: e.originServerTs),
          ],
          ownReactions: [
            for (final e in t.events)
              if (e.senderId == me &&
                  {
                    EventTypes.Reaction,
                    EventTypes.Redaction,
                  }.contains(e.type)) ...[
                e.originServerTs,
                ?e.redactedBecause?.originServerTs,
              ],
          ],
        ))
          // Older than what's loaded: its bridged copy may just not be loaded.
          if (oldestShown == null ||
              !x.ts.isBefore(oldestShown) ||
              !t.canRequestHistory)
            t.room.localSmsEvent(x),
    ];
    if (local.isEmpty) return events;
    return [
      ...events,
      ...local,
    ].sorted((a, b) => b.originServerTs.compareTo(a.originServerTs));
  }

  List<Event> _visibleMatrixEvents({String? exceptionEventId}) {
    final own = timeline!.events.filterByVisibleInGui(
      exceptionEventId: exceptionEventId,
      threadId: activeThreadId,
    );
    if (!isMerged) return own;
    final all = [timeline!, ...mergedTimelines];
    // Show nothing older than the oldest loaded event of a timeline that
    // still has more history, so no messages are missing in between.
    final cutoff = all
        .where((t) => t.canRequestHistory && t.events.isNotEmpty)
        .map((t) => t.events.last.originServerTs)
        .maxOrNull;
    return [
          ...own,
          for (final t in mergedTimelines)
            ...t.events.filterByVisibleInGui(
              exceptionEventId: exceptionEventId,
            ),
        ]
        .where((e) => cutoff == null || !e.originServerTs.isBefore(cutoff))
        .sorted((a, b) => b.originServerTs.compareTo(a.originServerTs));
  }

  /// The newest incoming message the send network has already followed.
  DateTime? _followedUntil;

  Event? get _newestIncoming => newestIncoming([
    ?timeline?.events,
    for (final t in mergedTimelines) t.events,
  ], room.client.userID);

  /// LJ fork: replies follow the person to the network they last wrote on.
  /// Never while a message is being written: it goes where it was started.
  void _followNetwork() {
    final followedUntil = _followedUntil;
    if (followedUntil == null ||
        timeline?.allowNewEvent != true ||
        !isMerged ||
        selectMode ||
        replyEvent != null ||
        editEvent != null ||
        sendController.text.isNotEmpty) {
      return;
    }
    final newest = _newestIncoming;
    if (newest == null || !newest.originServerTs.isAfter(followedUntil)) return;
    if (newest.room.id == roomId) {
      _followedUntil = newest.originServerTs;
    } else if (newest.room.canSendDefaultMessages) {
      switchNetwork(newest.room);
    }
  }

  /// Sends on [to], one of the merged chats, from now on. The chat stays as
  /// it is on screen, along with anything typed.
  void switchNetwork(Room to) {
    final next = mergedTimelines.firstWhereOrNull((t) => t.room.id == to.id);
    final current = timeline;
    if (next == null || current == null) return;
    if (currentlyTyping) {
      typingCoolDown?.cancel();
      typingCoolDown = null;
      currentlyTyping = false;
      room.setTyping(false);
    }
    final text = sendController.text;
    _clearDraft();
    setState(() {
      _followedUntil = _newestIncoming?.originServerTs ?? DateTime(0);
      activeThreadId = null;
      _networkRoomId = to.id;
      if (current.allowNewEvent) {
        timeline = next;
        mergedTimelines = [
          current,
          for (final t in mergedTimelines)
            if (t != next) t,
        ];
      } else {
        // Looking at old messages: that timeline gets no new ones, so reload.
        for (final t in mergedTimelines) {
          t.cancelSubscriptions();
        }
        mergedTimelines = [];
        _scrolledUp = false;
        loadTimelineFuture = _getTimeline();
      }
      if (text.isEmpty) _loadDraft();
      _inputTextIsEmpty = sendController.text.isEmpty;
    });
    // Saves the unsent text as the new network's draft.
    if (text.isNotEmpty && editEvent == null) onInputBarChanged(text);
  }

  Future<void> reloadMergedTimelines() async {
    for (final t in mergedTimelines) {
      t.cancelSubscriptions();
    }
    mergedTimelines = [];
    final loaded = <Timeline>[];
    for (final other in room.client.mergedWith(room.id)) {
      final t = await other.getTimeline(
        onUpdate: updateView,
        onInsert: (i) => _insert(i, other.id),
      );
      t.requestKeys(onlineKeyBackupOnly: false);
      loaded.add(t);
    }
    if (!mounted) {
      for (final t in loaded) {
        t.cancelSubscriptions();
      }
      return;
    }
    setState(() => mergedTimelines = loaded);
  }

  Future<void> requestFuture() async {
    final timeline = this.timeline;
    if (timeline == null) return;
    Logs().v('Requesting future...');

    final mostRecentEvent = timeline.events.filterByVisibleInGui().firstOrNull;

    await timeline.requestFuture(historyCount: _loadHistoryCount);

    if (mostRecentEvent != null) {
      setReadMarker(eventId: mostRecentEvent.eventId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final index = timeline.events.filterByVisibleInGui().indexOf(
          mostRecentEvent,
        );
        if (index >= 0) {
          scrollController.scrollToIndex(
            index,
            preferPosition: AutoScrollPosition.begin,
          );
        }
      });
    }
  }

  void _updateScrollController() {
    if (!mounted) {
      return;
    }
    if (!scrollController.hasClients) return;
    if (timeline?.allowNewEvent == false ||
        scrollController.position.pixels > 0 && _scrolledUp == false) {
      setState(() => _scrolledUp = true);
    } else if (scrollController.position.pixels <= 0 && _scrolledUp == true) {
      setState(() => _scrolledUp = false);
      setReadMarker();
    }
  }

  void _loadDraft() {
    final prefs = Matrix.of(context).store;
    final draft = pickDraft(
      prefs.getString('draft_$roomId'),
      prefs.getInt('draft_ts_$roomId') ?? 0,
      // initState: sendingClient (behind `room`) is set later.
      serverCopiesAllowed()
          ? (_networkRoomId == null ? widget.room : room).serverDraft
          : null,
    );
    if (draft.isNotEmpty) {
      sendController.text = draft;
    }
  }

  Future<void> _shareItems() async {
    final shareItems = widget.shareItems;
    if (shareItems == null || shareItems.isEmpty) return;
    if (!room.otherPartyCanReceiveMessages) {
      final theme = Theme.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: theme.colorScheme.errorContainer,
          closeIconColor: theme.colorScheme.onErrorContainer,
          content: Text(
            L10n.of(context).otherPartyNotLoggedIn,
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          showCloseIcon: true,
        ),
      );
      return;
    }
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    for (final item in shareItems) {
      if (item is FileShareItem) continue;
      if (item is TextShareItem) room.sendTextEvent(item.value);
      if (item is ContentShareItem) room.sendCopy(item.value);
    }
    final files = shareItems
        .whereType<FileShareItem>()
        .map((item) => item.value)
        .toList();
    if (files.isEmpty) return;
    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  /// LJ fork: Esc backs out one step: selection, emoji picker, reply,
  /// thread, then closes the chat.
  void escapeAction() {
    if (selectMode) return clearSelectedEvents();
    if (showEmojiPicker) return hideEmojiPicker();
    if (replyEvent != null) return setState(() => replyEvent = null);
    if (activeThreadId != null) return closeThread();
    context.go('/rooms');
  }

  KeyEventResult _customEnterKeyHandling(FocusNode node, KeyEvent evt) {
    // LJ fork: with the suggestion list open, Enter/Tab pick the highlighted
    // entry and Escape closes the list (arrows are handled by Autocomplete).
    if (suggestionState.open && evt is KeyDownEvent) {
      final key = evt.logicalKey;
      if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.tab) {
        suggestionState.accept?.call();
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.escape) {
        suggestionState.open = false;
        return KeyEventResult.ignored;
      }
    }
    if (evt is KeyDownEvent &&
        evt.logicalKey == LogicalKeyboardKey.arrowUp &&
        !PlatformInfos.isMobile &&
        editEvent == null &&
        replyEvent == null &&
        sendController.text.isEmpty) {
      _editLastSentMessage();
      return KeyEventResult.handled;
    }

    if (evt is KeyDownEvent &&
        evt.logicalKey == LogicalKeyboardKey.escape &&
        editEvent != null) {
      _cancelEditWithConfirmation();
      return KeyEventResult.handled;
    }

    if (evt is KeyDownEvent && evt.logicalKey == LogicalKeyboardKey.escape) {
      escapeAction();
      return KeyEventResult.handled;
    }

    if ((HardwareKeyboard.instance.isControlPressed ||
            HardwareKeyboard.instance.isMetaPressed) &&
        evt.logicalKey.keyLabel == 'Enter') {
      if (evt is KeyDownEvent) {
        send();
      }
      return KeyEventResult.handled;
    }

    if (!HardwareKeyboard.instance.isShiftPressed &&
        evt.logicalKey.keyLabel == 'Enter' &&
        AppSettings.sendOnEnter.value) {
      if (evt is KeyDownEvent) {
        send();
      }
      return KeyEventResult.handled;
    } else if (evt.logicalKey.keyLabel == 'Enter' && evt is KeyDownEvent) {
      final currentLineNum =
          sendController.text
              .substring(0, sendController.selection.baseOffset)
              .split('\n')
              .length -
          1;
      final currentLine = sendController.text.split('\n')[currentLineNum];

      for (final pattern in [
        '- [ ] ',
        '- [x] ',
        '* [ ] ',
        '* [x] ',
        '- ',
        '* ',
        '+ ',
      ]) {
        if (currentLine.startsWith(pattern)) {
          if (currentLine == pattern) {
            return KeyEventResult.ignored;
          }
          sendController.text += '\n$pattern';
          return KeyEventResult.handled;
        }
      }

      return KeyEventResult.ignored;
    } else {
      return KeyEventResult.ignored;
    }
  }

  @override
  void initState() {
    _openWatch.start();
    inputFocus = FocusNode(onKeyEvent: _customEnterKeyHandling);

    scrollController.addListener(_updateScrollController);
    inputFocus.addListener(_inputFocusListener);
    LocalSms.changes.addListener(_onSmsChange);
    if (PlatformInfos.isAndroid) {
      unawaited(ReadAloud.stop(widget.room.contactRoomIds));
    }
    if (PlatformInfos.isWindows) {
      _awayRecheck = Timer.periodic(const Duration(seconds: 30), (_) {
        if (room.notificationCount > 0 || room.hasNewMessages) setReadMarker();
      });
    }

    _loadDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _shareItems();
      _checkMatrixRtcCallSupport();
      if (widget.action == 'call') {
        Matrix.of(context).activeCallRoomId.value = room.id;
      }
    });
    web.window.addEventListener('paste', _handleClipboardFilePasteWeb);

    super.initState();
    _displayChatDetailsColumn = ValueNotifier(
      AppSettings.displayChatDetailsColumn.value,
    );

    bigEmojis = defaultEmojiSet.fold(
      <String>{},
      (emojis, category) => {
        ...emojis,
        ...(category.emoji.map((emoji) => emoji.emoji)),
      },
    );

    sendingClient = Matrix.of(context).client;
    final lastEventThreadId =
        room.lastEvent?.relationshipType == RelationshipTypes.thread
        ? room.lastEvent?.relationshipEventId
        : null;
    readMarkerEventId = room.hasNewMessages
        ? lastEventThreadId ?? room.fullyRead
        : '';
    WidgetsBinding.instance.addObserver(this);
    _tryLoadTimeline();
    room.pruneSentScheduled().catchError(
      (e) => Logs().w('Prune sent scheduled messages failed', e),
    );
  }

  Future<void> _checkMatrixRtcCallSupport() async {
    try {
      final urls = await room.client.getLiveKitServiceUrls();
      if (urls.isEmpty) return;
      setState(() {
        supportLiveKitCalls = true;
      });
    } catch (e) {
      Logs().d('Unable to check MatrixRTC call support', e);
    }
  }

  final Set<String> expandedEventIds = {};

  void expandEventsFrom(Event event, bool expand) {
    final events = visibleEvents();
    final start = events.indexOf(event);
    setState(() {
      for (var i = start; i < events.length; i++) {
        final event = events[i];
        if (!event.isCollapsedState) return;
        if (expand) {
          expandedEventIds.add(event.eventId);
        } else {
          expandedEventIds.remove(event.eventId);
        }
      }
    });
  }

  Future<void> _tryLoadTimeline() async {
    if (room.membership == .invite) return;

    final initialEventId = widget.eventId;
    loadTimelineFuture = _getTimeline();
    try {
      await loadTimelineFuture;
      if (!mounted || timeline == null) return;
      // We launched the chat with a given initial event ID:
      if (initialEventId != null) {
        scrollToEventId(initialEventId);
        return;
      }

      var readMarkerEventIndex = readMarkerEventId.isEmpty
          ? -1
          : visibleEvents(
              exceptionEventId: readMarkerEventId,
            ).indexWhere((e) => e.eventId == readMarkerEventId);

      // Read marker is existing but not found in first events. Try a single
      // requestHistory call before opening timeline on event context:
      if (readMarkerEventId.isNotEmpty && readMarkerEventIndex == -1) {
        logOpenStep('read marker not loaded, fetching history');
        await timeline?.requestHistory(historyCount: _loadHistoryCount);
        logOpenStep('history fetched');
        readMarkerEventIndex = visibleEvents(
          exceptionEventId: readMarkerEventId,
        ).indexWhere((e) => e.eventId == readMarkerEventId);
      }

      if (readMarkerEventIndex > 1) {
        Logs().v('Scroll up to visible event', readMarkerEventId);
        scrollToEventId(readMarkerEventId, highlightEvent: false);
      } else if (readMarkerEventId.isNotEmpty && readMarkerEventIndex == -1) {
        _showScrollUpMaterialBanner(readMarkerEventId);
      }

      // LJ fork: whichever of a merged contact's chats was opened (e.g. from
      // one network's view), start on the network they last wrote on. Not
      // when sharing: that goes to the chat that was picked.
      if (!mounted) return;
      if (widget.shareItems?.isEmpty ?? true) {
        _followedUntil = DateTime(0);
        _followNetwork();
      }

      // Mark room as read on first visit if requirements are fulfilled
      setReadMarker();
      logOpenStep('positioned at read marker');

      if (!mounted) return;
    } catch (e, s) {
      ErrorReporter(context, 'Unable to load timeline').onErrorCallback(e, s);
      rethrow;
    }
  }

  String? scrollUpBannerEventId;

  void discardScrollUpBannerEventId() => setState(() {
    scrollUpBannerEventId = null;
  });

  void _showScrollUpMaterialBanner(String eventId) => setState(() {
    scrollUpBannerEventId = eventId;
  });

  String? animateInEventId;

  Future<void> _insert(int index, String insertedIn) async {
    if (index > 0 || insertedIn != roomId) return;
    final firstEvent = timeline?.events.firstOrNull;
    final eventId = firstEvent?.transactionId ?? firstEvent?.eventId;
    animateInEventId = eventId;
    await Future.delayed(FluffyThemes.animationDuration);
    if (animateInEventId == eventId) animateInEventId = null;
  }

  void updateView() {
    if (!mounted) return;
    _followNetwork();
    setReadMarker();
    setState(() {});
  }

  Future<void>? loadTimelineFuture;

  /// LJ fork: timings of opening a chat, in the log as [ChatOpen].
  final _openWatch = Stopwatch();
  bool _firstEventsDrawn = false;
  void logOpenStep(String step) {
    final line =
        '[ChatOpen] ${room.id} $step at ${_openWatch.elapsedMilliseconds} ms';
    Logs().i(line);
    OpenLog.write(line);
  }

  /// Why the read marker was or wasn't sent, during the first minute after
  /// opening (repeats of the same reason are skipped).
  String? _lastReadReason;
  void _readWhy(String reason) {
    if (_openWatch.elapsed > const Duration(minutes: 1)) return;
    if (reason == _lastReadReason) return;
    _lastReadReason = reason;
    logOpenStep('read marker: $reason');
  }

  /// Called by the event list when it first has messages to draw.
  void onEventsDrawn() {
    if (_firstEventsDrawn) return;
    _firstEventsDrawn = true;
    logOpenStep('first messages drawn');
  }

  Future<void> _getTimeline({EventId? eventContextId}) async {
    final matrix = Matrix.of(context);
    await matrix.client.roomsLoading;
    await matrix.client.accountDataLoading;
    logOpenStep('rooms + account data ready');
    if (eventContextId != null &&
        (!eventContextId.isValidMatrixIdStrict() ||
            eventContextId.sigil != '\$')) {
      eventContextId = null;
    }
    try {
      timeline?.cancelSubscriptions();
      final id = roomId;
      timeline =
          widget.timeline ??
          await room.getTimeline(
            onUpdate: updateView,
            onInsert: (i) => _insert(i, id),
            eventContextId: eventContextId,
          );
    } catch (e, s) {
      Logs().w('Unable to load timeline on event ID $eventContextId', e, s);
      if (!mounted) return;
      timeline = await room.getTimeline(onUpdate: updateView);
      if (!mounted) return;
      if (e is TimeoutException || e is IOException) {
        _showScrollUpMaterialBanner(eventContextId!);
      }
    }
    logOpenStep('timeline loaded (${timeline!.events.length} events)');
    timeline!.requestKeys(onlineKeyBackupOnly: false);
    if (room.markedUnread) room.markUnread(false);
    if (mergedTimelines.isEmpty) await reloadMergedTimelines();
    _followedUntil ??= _newestIncoming?.originServerTs ?? DateTime(0);
    logOpenStep('merged chats loaded (${mergedTimelines.length})');
    _refreshLocalSms();

    return;
  }

  String? scrollToEventIdMarker;
  late final List<String> highlightTerms = searchTerms(widget.highlight);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!userPresent(state)) return;
    if (!mounted) return;
    setReadMarker();
  }

  /// Desktop: catch up on messages that arrived while the user was away,
  /// once they're back at the computer with this chat still open.
  Timer? _awayRecheck;

  EventId? _setReadMarkerEventId;

  void setReadMarker({EventId? eventId}) {
    // LJ fork: incognito = read without telling anyone (or other devices).
    if (AppSettings.incognito.value) {
      _readWhy('skipped, incognito');
      return;
    }
    // LJ fork: only a focused window with someone at it counts as read.
    if (!userPresent(WidgetsBinding.instance.lifecycleState)) {
      _readWhy(
        'skipped, nobody looking (${WidgetsBinding.instance.lifecycleState?.name}, idle ${systemIdleTime()?.inSeconds}s)',
      );
      return;
    }

    final setOnLatestEvent = eventId == null;

    // We only set read marker if we are at the bottom
    if (_scrolledUp && setOnLatestEvent) {
      _readWhy('skipped, scrolled up');
      return;
    }

    // We do not set read marker if we offer user the scroll up banner
    if (scrollUpBannerEventId != null) {
      _readWhy('skipped, "jump to unread" banner shown');
      return;
    }

    // Merged chats are on screen too: mark them read along with this one.
    if (setOnLatestEvent) {
      for (final t in mergedTimelines) {
        final other = t.room;
        final last = other.lastEvent?.eventId;
        if (last == null || !last.isValidMatrixIdStrict()) continue;
        if (!other.hasNewMessages && other.notificationCount == 0) continue;
        if (other.fullyRead == last) {
          // ignore: unawaited_futures
          _clearStaleUnreadCount(other, last);
          continue;
        }
        // ignore: unawaited_futures
        t
            .setReadMarker(
              eventId: last,
              public: AppSettings.sendPublicReadReceipts.value,
            )
            .then((_) => _clearStaleUnreadCount(other, last));
      }
    }

    // We do not set read marker if timeline is empty
    final timeline = this.timeline;
    if (timeline == null || timeline.events.isEmpty) {
      _readWhy('skipped, timeline not loaded');
      return;
    }

    // Do not set read marker on rtc notification while call is active. This
    // mutes callkit.
    if (room.hasActiveMatrixRtcCall &&
        timeline.events.first.type == RtcNotificationContent.eventType) {
      return;
    }

    eventId ??= timeline.events.firstWhereOrNull((event) {
      if (event.eventId == room.lastEvent?.eventId) return true;
      if (room.client.pushruleEvaluator.match(event).notify) {
        return true;
      }
      final original = event.originalSource;
      if (original != null &&
          room.client.pushruleEvaluator
              .match(Event.fromMatrixEvent(original, room))
              .notify) {
        return true;
      }
      return false;
    })?.eventId;

    // LJ fork: Matrix never counts a reaction as unread, but the bridged app
    // (e.g. Google Messages) keeps the chat unread until the reaction is read.
    final newest = timeline.events.firstOrNull;
    final readReaction =
        setOnLatestEvent &&
        newest != null &&
        newest.type == EventTypes.Reaction &&
        newest.senderId != room.client.userID &&
        newest.status.isSynced &&
        room.fullyRead != newest.eventId;
    if (readReaction) eventId = newest.eventId;

    if (setOnLatestEvent && (room.hasNewMessages || room.isUnread)) {
      eventId ??=
          room.lastEvent?.eventId ?? timeline.events.firstOrNull?.eventId;
    }

    // There is no event we could place a read marker
    if (eventId == null) {
      _readWhy('skipped, no event to mark');
      return;
    }

    // This is a sending event, we do not set a readmarker yet
    if (eventId.isValidMatrixIdStrict() == false) {
      _readWhy('skipped, newest event still sending');
      return;
    }

    // We are already setting a read marker on this event
    if (_setReadMarkerEventId == eventId) return;

    // Already set a read marker on this event
    if (room.fullyRead == eventId && !setOnLatestEvent) return;

    // Set a readmarker on a specific event, not latest, but room is not unread
    // at all.
    if (setOnLatestEvent &&
        !readReaction &&
        !room.hasNewMessages &&
        room.notificationCount == 0) {
      _readWhy('nothing unread');
      return;
    }

    Logs().d('Set read marker...', eventId);
    _readWhy('sending for $eventId');
    _setReadMarkerEventId = eventId;
    // ignore: unawaited_futures
    timeline
        .setReadMarker(
          eventId: eventId,
          public: AppSettings.sendPublicReadReceipts.value,
        )
        .then((_) {
          _readWhy('server accepted $eventId');
          return _clearStaleUnreadCount(room, eventId!);
        })
        .catchError((Object e) => _readWhy('server error: $e'))
        .whenComplete(() {
          if (_setReadMarkerEventId == eventId) _setReadMarkerEventId = null;
        });
  }

  /// Synapse sends no sync update when a receipt doesn't move, so a count
  /// that went stale locally would never clear. Read up to the newest
  /// message = nothing unread; zero it the same way the SDK applies local
  /// updates, which also persists it.
  Future<void> _clearStaleUnreadCount(Room room, String eventId) async {
    if (room.lastEvent?.eventId != eventId) return;
    if (room.notificationCount == 0 && room.highlightCount == 0) return;
    await room.client.handleSync(
      SyncUpdate(
        nextBatch: '',
        rooms: RoomsUpdate(
          join: {
            room.id: JoinedRoomUpdate(
              unreadNotifications: UnreadNotificationCounts(
                notificationCount: 0,
                highlightCount: 0,
              ),
            ),
          },
        ),
      ),
    );
  }

  @override
  void dispose() {
    LocalSms.changes.removeListener(_onSmsChange);
    _smsChangeDebounce?.cancel();
    _awayRecheck?.cancel();
    timeline?.cancelSubscriptions();
    timeline = null;
    for (final t in mergedTimelines) {
      t.cancelSubscriptions();
    }
    _storeInputTimeoutTimer?.cancel();
    typingCoolDown?.cancel();
    typingTimeout?.cancel();
    sendController.dispose();
    scrollController.dispose();
    inputFocus.removeListener(_inputFocusListener);
    inputFocus.dispose();
    pageFocus.dispose();
    _displayChatDetailsColumn.dispose();
    web.window.removeEventListener('paste', _handleClipboardFilePasteWeb);
    if (currentlyTyping) room.setTyping(false);
    MxcImage.clearCache(widget.room.id);
    super.dispose();
  }

  TextEditingController sendController = TextEditingController();

  void setSendingClient(Client c) {
    // first cancel typing with the old sending client
    if (currentlyTyping) {
      // no need to have the setting typing to false be blocking
      typingCoolDown?.cancel();
      typingCoolDown = null;
      room.setTyping(false);
      currentlyTyping = false;
    }
    // then cancel the old timeline
    // fixes bug with read reciepts and quick switching
    loadTimelineFuture = _getTimeline(eventContextId: room.fullyRead).onError(
      ErrorReporter(
        context,
        'Unable to load timeline after changing sending Client',
      ).onErrorCallback,
    );

    // then set the new sending client
    setState(() => sendingClient = c);
  }

  void setActiveClient(Client c) => setState(() {
    Matrix.of(context).setActiveClient(c);
  });

  Future<void> send() async {
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    if (sendController.text.trim().isEmpty) return;
    final withEmoji = convertEmoticons(sendController.text);
    if (withEmoji != sendController.text) sendController.text = withEmoji;
    _clearDraft();
    var parseCommands = true;

    final commandMatch = RegExp(r'^\/(\w+)').firstMatch(sendController.text);
    if (commandMatch != null &&
        !sendingClient.commands.keys.contains(commandMatch[1]!.toLowerCase())) {
      final l10n = L10n.of(context);
      final dialogResult = await showOkCancelAlertDialog(
        context: context,
        title: l10n.commandInvalid,
        message: l10n.commandMissing(commandMatch[0]!),
        okLabel: l10n.sendAsText,
        cancelLabel: l10n.cancel,
      );
      if (dialogResult == OkCancelResult.cancel) return;
      parseCommands = false;
    }

    if (currentlyTyping) {
      typingCoolDown?.cancel();
      currentlyTyping = false;
      room.setTyping(false);
    }

    // LJ fork: in a merged chat a reply/edit goes to the room (network) of
    // the message it refers to, not to the room that happens to be open.
    final target = editEvent?.room ?? replyEvent?.room ?? room;

    // LJ fork: no data → the bridge can't reach the phone, so text directly.
    if (editEvent == null &&
        LocalSms.enabled &&
        target.isSmsRoom &&
        !await LocalSms.online()) {
      if (!mounted) return;
      final numbers = target.smsNumbers.values.toList();
      if (numbers.length != 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No data: group texts can only be sent from Google Messages',
            ),
          ),
        );
        return;
      }
      try {
        await LocalSms.send(numbers.single, sendController.text);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Text not sent: $e')));
        return;
      }
      if (!mounted) return;
      setState(() {
        sendController.clear();
        _inputTextIsEmpty = true;
        replyEvent = null;
      });
      return;
    }

    // LJ fork: replying makes an unknown number known (out of that folder).
    if (target.isUnknownSender) target.setKnownSender();
    // ignore: unawaited_futures
    target.sendTextEvent(
      sendController.text,
      inReplyTo: replyEvent,
      editEventId: editEvent?.eventId,
      parseCommands: parseCommands,
      threadRootEventId: target.id == room.id ? activeThreadId : null,
    );
    sendController.value = TextEditingValue(
      text: pendingText,
      selection: const TextSelection.collapsed(offset: 0),
    );

    setState(() {
      sendController.text = pendingText;
      _inputTextIsEmpty = pendingText.isEmpty;
      replyEvent = null;
      editEvent = null;
      pendingText = '';
    });
  }

  Future<void> sendFileAction({FileType type = FileType.any}) async {
    final files = await selectFiles(context, allowMultiple: true, type: type);
    if (files.isEmpty) return;
    if (!mounted) return;
    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  Future<void> sendImageFromClipBoard(Uint8List? image) async {
    if (image == null) return;
    // Windows' Pasteboard gives an uncompressed BMP; send a PNG.
    if (image.length > 2 && image[0] == 0x42 && image[1] == 0x4D) {
      image = await compute(_bmpToPng, image) ?? image;
    }
    if (!mounted) return;
    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        // On desktop XFile.fromData ignores `name`; the name comes from
        // `path`. Without it the image is sent as application/octet-stream.
        files: [
          XFile.fromData(
            image!,
            path: 'screenshot-${DateTime.now().millisecondsSinceEpoch}.png',
            mimeType: 'image/png',
          ),
        ],
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  static Uint8List? _bmpToPng(Uint8List bmp) {
    final decoded = img.decodeBmp(bmp);
    return decoded == null ? null : img.encodePng(decoded);
  }

  Future<void> openGalleryAction() async {
    inputFocus.unfocus();
    final files = await ImagePicker().pickMultipleMedia(
      requestFullMetadata: false,
    );
    if (files.isEmpty) return;
    if (!mounted) return;

    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: files,
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  Future<void> openCameraAction() async {
    inputFocus.unfocus();
    final file = await ImagePicker().pickImage(source: ImageSource.camera);
    if (file == null) return;
    if (!mounted) return;

    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: [file],
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  Future<void> _handleClipboardFilePasteWeb(web.Event event) async {
    if (event is! web.ClipboardEvent) return;

    final clipboardFiles = event.clipboardData?.files;
    final length = clipboardFiles?.length ?? 0;
    if (clipboardFiles == null || length < 1) return;

    // Browser will clear clipboardData when we await!
    // We MUST extract the files synchronously first.
    final localFiles = clipboardFiles.toList();

    if (localFiles.isEmpty) return;

    event.preventDefault();
    event.stopPropagation();

    final xFilesResult = await showFutureLoadingDialog(
      context: context,
      future: () async {
        // Convert one after another seems to be more stable
        final xFiles = <XFile>[];
        for (final file in localFiles) {
          xFiles.add(await webToXFile(file));
        }
        return xFiles;
      },
    );
    final xFiles = xFilesResult.result;
    if (xFiles == null || xFiles.isEmpty) return;

    if (!mounted) return;
    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: xFiles,
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  Future<void> _handleClipboardImagePaste() async {
    // LJ fork: a fresh image (screenshot) wins over a file list; Windows can
    // keep an old copied file on the clipboard next to the new screenshot.
    final image = await Pasteboard.image;
    if (image != null) {
      await sendImageFromClipBoard(image);
      return;
    }
    final files = await Pasteboard.files();
    if (files.isNotEmpty) {
      if (!mounted) return;
      final sent = await showAdaptiveDialog<bool>(
        context: context,
        builder: (c) => SendFileDialog(
          files: files.map(XFile.new).toList(),
          room: replyTarget,
          outerContext: context,
          threadRootEventId: activeThreadId,
          threadLastEventId: threadLastEventId,
          inReplyTo: replyEvent,
        ),
      );
      if (sent == true && mounted) setState(() => replyEvent = null);
      return;
    }
    // No image in clipboard — fall back to pasting text
    final textData = await Clipboard.getData('text/plain');
    if (textData?.text != null) {
      final selection = sendController.selection;
      final text = sendController.text;
      final newText = text.replaceRange(
        selection.start,
        selection.end,
        textData!.text!,
      );
      sendController.value = TextEditingValue(
        text: newText,
        selection: TextSelection.collapsed(
          offset: selection.start + textData.text!.length,
        ),
      );
      onInputBarChanged(sendController.text);
    }
  }

  Future<void> openVideoCameraAction() async {
    inputFocus.unfocus();
    final file = await ImagePicker().pickVideo(
      source: ImageSource.camera,
      maxDuration: const Duration(minutes: 1),
    );
    if (file == null) return;
    if (!mounted) return;

    final sent = await showAdaptiveDialog<bool>(
      context: context,
      builder: (c) => SendFileDialog(
        files: [file],
        room: replyTarget,
        outerContext: context,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
        inReplyTo: replyEvent,
      ),
    );
    if (sent == true && mounted) setState(() => replyEvent = null);
  }

  Future<void> onVoiceMessageSend(
    String path,
    int duration,
    List<int> waveform,
    String fileName,
  ) async {
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final bytesResult = await showFutureLoadingDialog(
      context: context,
      future: () => XFile(path).readAsBytes(),
    );
    var bytes = bytesResult.result;
    if (bytes == null) return;

    // Android's MediaMuxer writes broken Ogg containers:
    if (PlatformInfos.isAndroid && fileName.endsWith('.ogg')) {
      bytes = remuxOggOpus(bytes);
    }

    final mimeType = lookupMimeType(fileName, headerBytes: bytes);
    final extension = mimeType == null ? null : extensionFromMime(mimeType);
    if (extension != null) {
      fileName =
          'voice_message_${DateTime.now().millisecondsSinceEpoch}.$extension';
    }

    final file = MatrixAudioFile(
      bytes: bytes,
      name: fileName,
      mimeType: mimeType,
    );

    try {
      await replyTarget.sendFileEvent(
        file,
        inReplyTo: replyEvent,
        threadRootEventId: activeThreadId,
        extraContent: {
          'info': {...file.info, 'duration': duration},
          'org.matrix.msc3245.voice': {},
          'org.matrix.msc1767.audio': {
            'duration': duration,
            'waveform': waveform,
          },
        },
      );
    } catch (e) {
      if (!mounted) return;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(e.toLocalizedString(context))),
      );
      return;
    }
    setState(() {
      replyEvent = null;
    });
    return;
  }

  /// LJ fork: sends a KLIPY GIF as a normal animated image so bridges
  /// (WhatsApp, Google Messages, ...) treat it like any picture.
  Future<void> sendGif(KlipyGif gif) async {
    final proceed = await showTrustUserInRoomDialog(context, room);
    if (!mounted || !proceed) return;
    hideEmojiPicker();
    final bytes = await showFutureLoadingDialog(
      context: context,
      future: () async {
        final resp = await http.get(Uri.parse(gif.sendUrl));
        if (resp.statusCode != 200) throw Exception('GIF ${resp.statusCode}');
        return resp.bodyBytes;
      },
    );
    final data = bytes.result;
    if (data == null || !mounted) return;
    final reply = replyEvent;
    final target = replyTarget;
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    setState(() => replyEvent = null);
    try {
      await target.sendFileEvent(
        MatrixImageFile(
          bytes: data,
          name: '${gif.title}.gif',
          mimeType: 'image/gif',
          width: gif.width,
          height: gif.height,
        ),
        inReplyTo: reply,
        threadRootEventId: activeThreadId,
        threadLastEventId: threadLastEventId,
      );
    } catch (e) {
      if (!mounted) return;
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text(e.toLocalizedString(context))),
      );
    }
  }

  void hideEmojiPicker() {
    setState(() => showEmojiPicker = false);
  }

  void emojiPickerAction() {
    if (showEmojiPicker) {
      inputFocus.requestFocus();
    } else {
      inputFocus.unfocus();
    }
    setState(() => showEmojiPicker = !showEmojiPicker);
  }

  void _inputFocusListener() {
    if (showEmojiPicker && inputFocus.hasFocus) {
      setState(() => showEmojiPicker = false);
    }
  }

  Future<void> sendLocationAction() async {
    await showAdaptiveDialog(
      context: context,
      builder: (c) => SendLocationDialog(room: room),
    );
  }

  String _getSelectedEventString() {
    var copyString = '';
    if (selectedEvents.length == 1) {
      return selectedEvents.first.getDisplayEvent(timeline!).body;
    }
    for (final event in selectedEvents) {
      if (copyString.isNotEmpty) copyString += '\n\n';
      copyString += event.getDisplayEvent(timeline!).body;
    }
    return copyString;
  }

  void copyEventsAction() {
    Clipboard.setData(ClipboardData(text: _getSelectedEventString()));
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
  }

  Future<void> reportEventAction() async {
    final event = selectedEvents.single;
    final l10n = L10n.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (!mounted) return;
    final reason = await showTextInputDialog(
      context: context,
      title: l10n.whyDoYouWantToReportThis,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
      hintText: l10n.reason,
    );
    if (reason == null || reason.isEmpty) return;
    if (!mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => Matrix.of(
        context,
      ).client.reportEvent(event.roomId!, event.eventId, reason: reason),
    );
    if (result.error != null) return;
    if (!mounted) return;
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
    scaffoldMessenger.showSnackBar(
      SnackBar(content: Text(l10n.contentHasBeenReported)),
    );
  }

  Future<void> deleteErrorEventsAction() async {
    try {
      if (selectedEvents.any((event) => event.status != EventStatus.error)) {
        throw Exception(
          'Tried to delete failed to send events but one event is not failed to sent',
        );
      }
      for (final event in selectedEvents) {
        await event.cancelSend();
      }
      setState(selectedEvents.clear);
    } catch (e, s) {
      if (!mounted) return;
      ErrorReporter(
        context,
        'Error while delete error events action',
      ).onErrorCallback(e, s);
    }
  }

  Future<void> redactEventsAction() async {
    final reasonInput = selectedEvents.any((event) => event.status.isSent)
        ? await showTextInputDialog(
            context: context,
            title: L10n.of(context).redactMessage,
            message: L10n.of(context).redactMessageDescription,
            isDestructive: true,
            hintText: L10n.of(context).optionalRedactReason,
            maxLength: 255,
            maxLines: 3,
            minLines: 1,
            okLabel: L10n.of(context).remove,
            cancelLabel: L10n.of(context).cancel,
          )
        : null;
    if (reasonInput == null) return;
    final reason = reasonInput.isEmpty ? null : reasonInput;
    if (!mounted) return;
    await showFutureLoadingDialog(
      context: context,
      futureWithProgress: (onProgress) async {
        final count = selectedEvents.length;
        for (final (i, event) in selectedEvents.indexed) {
          onProgress(i / count);
          if (event.status.isSent) {
            if (event.canRedact) {
              await event.redactEvent(reason: reason);
            } else {
              final client = currentRoomBundle.firstWhere(
                (cl) => selectedEvents.first.senderId == cl!.userID,
                orElse: () => null,
              );
              if (client == null) {
                return;
              }
              final room = client.getRoomById(roomId)!;
              await Event.fromJson(
                event.toJson(),
                room,
              ).redactEvent(reason: reason);
            }
          } else {
            await event.cancelSend();
          }
        }
      },
    );
    setState(() {
      showEmojiPicker = false;
      selectedEvents.clear();
    });
  }

  List<Client?> get currentRoomBundle {
    final clients = Matrix.of(context).currentBundle!;
    clients.removeWhere((c) => c!.getRoomById(roomId) == null);
    return clients;
  }

  bool get canRedactSelectedEvents {
    if (isArchived) return false;
    final clients = Matrix.of(context).currentBundle;
    for (final event in selectedEvents) {
      if (!event.status.isSent) return false;
      if (event.canRedact == false &&
          !(clients!.any((cl) => event.senderId == cl!.userID))) {
        return false;
      }
    }
    return true;
  }

  bool get canPinSelectedEvents {
    if (isArchived ||
        !room.canChangeStateEvent(EventTypes.RoomPinnedEvents) ||
        selectedEvents.length != 1 ||
        !selectedEvents.single.status.isSent ||
        activeThreadId != null) {
      return false;
    }
    return true;
  }

  bool get canEditSelectedEvents {
    if (isArchived ||
        selectedEvents.length != 1 ||
        !selectedEvents.first.status.isSent) {
      return false;
    }
    return currentRoomBundle.any(
      (cl) => selectedEvents.first.senderId == cl!.userID,
    );
  }

  Future<void> forwardEventsAction() async {
    if (selectedEvents.isEmpty) return;
    final timeline = this.timeline;
    if (timeline == null) return;

    final forwardEvents = List<Event>.from(
      selectedEvents,
    ).map((event) => event.getDisplayEvent(timeline)).toList();

    await showScaffoldDialog(
      context: context,
      builder: (context) => ShareScaffoldDialog(
        items: forwardEvents
            .map(
              (event) => ContentShareItem(
                event.content.copy()..remove('m.relates_to'),
              ),
            )
            .toList(),
      ),
    );
    if (!mounted) return;
    setState(() => selectedEvents.clear());
  }

  void sendAgainAction() {
    final event = selectedEvents.first;
    if (event.status.isError) {
      event.sendAgain();
    }
    final allEditEvents = event
        .aggregatedEvents(timeline!, RelationshipTypes.edit)
        .where((e) => e.status.isError);
    for (final e in allEditEvents) {
      e.sendAgain();
    }
    setState(() => selectedEvents.clear());
  }

  void replyAction({Event? replyTo}) {
    // LJ fork: a phone text has no Matrix event to reply to; just type.
    if (replyTo?.isLocalSms == true) return inputFocus.requestFocus();
    setState(() {
      replyEvent = replyTo ?? selectedEvents.first;
      selectedEvents.clear();
    });
    inputFocus.requestFocus();
  }

  Future<void> scrollToEventId(
    String eventId, {
    bool highlightEvent = true,
    bool timelineReloaded = false,
  }) async {
    if (!mounted) return;
    final foundEvent = [
      timeline!,
      ...mergedTimelines,
    ].expand((t) => t.events).firstWhereOrNull((e) => e.eventId == eventId);

    final threadRootId =
        foundEvent?.relationshipType == RelationshipTypes.thread
        ? foundEvent?.relationshipEventId
        : null;
    if (activeThreadId == null && threadRootId != null) {
      return scrollToEventId(threadRootId, highlightEvent: highlightEvent);
    }

    final eventIndex = foundEvent == null
        ? -1
        : visibleEvents(exceptionEventId: eventId).indexOf(foundEvent);

    if (eventIndex == -1) {
      if (foundEvent != null || timelineReloaded) return;
      setState(() {
        timeline = null;
        _scrolledUp = false;
        loadTimelineFuture = _getTimeline(eventContextId: EventId(eventId))
            .onError(
              ErrorReporter(
                context,
                'Unable to load timeline after scroll to ID',
              ).onErrorCallback,
            );
      });
      await loadTimelineFuture;
      WidgetsBinding.instance.addPostFrameCallback((timeStamp) {
        scrollToEventId(
          eventId,
          highlightEvent: highlightEvent,
          timelineReloaded: true,
        );
      });
      return;
    }
    if (highlightEvent) {
      setState(() {
        scrollToEventIdMarker = eventId;
      });
    }
    await scrollController.scrollToIndex(
      eventIndex + 1,
      duration: FluffyThemes.animationDuration,
      preferPosition: AutoScrollPosition.middle,
    );
    _updateScrollController();
  }

  Future<void> scrollDown() async {
    if (!timeline!.allowNewEvent) {
      setState(() {
        timeline = null;
        _scrolledUp = false;
        loadTimelineFuture = _getTimeline().onError(
          ErrorReporter(
            context,
            'Unable to load timeline after scroll down',
          ).onErrorCallback,
        );
      });
      await loadTimelineFuture;
    }
    scrollController.jumpTo(0);
  }

  void onEmojiSelected(_, Emoji? emoji) {
    typeEmoji(emoji);
    onInputBarChanged(sendController.text);
  }

  void typeEmoji(Emoji? emoji) {
    if (emoji == null) return;
    final text = sendController.text;
    final selection = sendController.selection;
    final start = selection.baseOffset == -1 ? 0 : selection.baseOffset;
    final newText = sendController.text.isEmpty
        ? emoji.emoji
        : text.replaceRange(selection.start, selection.end, emoji.emoji);
    sendController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        // don't forget an UTF-8 combined emoji might have a length > 1
        offset: start + emoji.emoji.length,
      ),
    );
  }

  static const _dictateChannel = MethodChannel(
    'io.github.ljlongwing.legacychat/dictate',
  );

  /// LJ fork: tap mic on Android = speech-to-text into the composer
  /// (long-press still records a voice message).
  Future<void> dictate() async {
    String? text;
    try {
      text = await _dictateChannel.invokeMethod<String>('listen');
    } on PlatformException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
      return;
    }
    if (text == null || text.isEmpty || !mounted) return;
    final existing = sendController.text;
    final newText = existing.isEmpty ? text : '$existing $text';
    sendController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
    onInputBarChanged(newText);
    inputFocus.requestFocus();
  }

  Future<void> readAloud(List<Event> events) async {
    final names = [for (final e in events) await ReadAloud.spokenName(e)];
    if (!mounted || timeline == null) return;
    await ReadAloud.speak(context, [
      for (final (i, e) in events.indexed)
        ReadAloud.describe(context, e, timeline!, name: names[i]),
    ]);
  }

  void readSelectedAloud() {
    final events = List.of(selectedEvents)
      ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
    clearSelectedEvents();
    readAloud(events);
  }

  /// Messages from others that were unread when this chat was opened.
  void readUnreadAloud() {
    final events = visibleEvents(); // newest first
    final i = readMarkerEventId.isEmpty
        ? 0
        : events.indexWhere((e) => e.eventId == readMarkerEventId);
    // shortcut: marker not loaded (huge backlog) → reads all loaded messages;
    // load further history first if that ever matters.
    final unread = (i == -1 ? events : events.take(i))
        .where((e) => ReadAloud.isReadable(e, room.client.userID))
        .toList()
        .reversed
        .toList();
    readAloud(unread);
  }

  /// LJ fork: AI summary of the unread messages, or the last 40 if few are
  /// unread, with replies that fill the input.
  void catchMeUp() {
    final events = visibleEvents(); // newest first
    final i = readMarkerEventId.isEmpty
        ? -1
        : events.indexWhere((e) => e.eventId == readMarkerEventId);
    final picked = (i < 5 ? events.take(40) : events.take(i.clamp(0, 200)))
        .toList();
    showCatchUp(context, room, picked.reversed.toList(), (reply) {
      sendController.text = reply;
      onInputBarChanged(reply);
    });
  }

  void translateSelected() {
    final event = selectedEvents.single;
    clearSelectedEvents();
    showTranslation(context, event);
  }

  void emojiPickerBackspace() {
    sendController
      ..text = sendController.text.characters.skipLast(1).toString()
      ..selection = TextSelection.fromPosition(
        TextPosition(offset: sendController.text.length),
      );
  }

  /// LJ fork: hide the selected messages in the user's own view only.
  Future<void> hideSelectedForMe() async {
    final before = room.hiddenForMe;
    final ids = {...before, ...selectedEvents.map((e) => e.eventId)};
    final count = ids.length - before.length;
    clearSelectedEvents();
    await room.setHiddenForMe(ids);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count == 1
              ? 'Message hidden for you'
              : '$count messages hidden for you',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            await room.setHiddenForMe(before);
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }

  void toggleSavedSelected() {
    final event = selectedEvents.single;
    room.client.toggleSaved(
      event,
      copyText(event.getDisplayEvent(timeline!).body),
    );
    clearSelectedEvents();
  }

  void clearSelectedEvents() {
    setState(() {
      selectedEvents.clear();
      showEmojiPicker = false;
    });
    if (!PlatformInfos.isMobile && pageFocus.hasFocus) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => inputFocus.requestFocus(),
      );
    }
  }

  void clearSingleSelectedEvent() {
    if (selectedEvents.length <= 1) {
      clearSelectedEvents();
    }
  }

  void _startEditingEvent(Event event, {bool clearSelection = false}) {
    final timeline = this.timeline;
    if (timeline == null) return;

    final client = currentRoomBundle.firstWhere(
      (c) => c?.userID == event.senderId,
      orElse: () => null,
    );
    if (client == null) return;

    setSendingClient(client);
    setState(() {
      pendingText = sendController.text;
      editEvent = event;
      sendController.text = event
          .getDisplayEvent(timeline)
          .calcLocalizedBody(MatrixLocals(L10n.of(context)), hideReply: true);
      if (clearSelection) selectedEvents.clear();
    });
    inputFocus.requestFocus();
  }

  void editSelectedEventAction() {
    _startEditingEvent(selectedEvents.first, clearSelection: true);
  }

  void _editLastSentMessage() {
    final timeline = this.timeline;
    if (timeline == null) return;

    final events = timeline.events.filterByVisibleInGui(
      threadId: activeThreadId,
    );

    final lastOwnMessage = events.firstWhereOrNull(
      (e) =>
          e.type == EventTypes.Message &&
          e.messageType == MessageTypes.Text &&
          e.status.isSent &&
          !e.redacted &&
          currentRoomBundle.any((c) => c?.userID == e.senderId),
    );

    if (lastOwnMessage == null) return;

    _startEditingEvent(lastOwnMessage);
  }

  Future<void> goToNewRoomAction() async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async {
        final users = await room.requestParticipants(
          [Membership.join, Membership.leave],
          true,
          false,
        );
        users.sort((a, b) => a.powerLevel.level.compareTo(b.powerLevel.level));
        final via = users
            .map((user) => user.id.domain)
            .whereType<String>()
            .toSet()
            .take(10)
            .toList();
        return room.client.joinRoom(
          room
              .getState(EventTypes.RoomTombstone)!
              .parsedTombstoneContent
              .replacementRoom,
          via: via,
        );
      },
    );
    if (result.error != null) return;
    if (!mounted) return;
    context.go('/rooms/${result.result!}');

    await showFutureLoadingDialog(context: context, future: room.leave);
  }

  void onSelectMessage(Event event) {
    if (event.isLocalSms) return; // LJ fork: no actions on phone texts
    if (!event.redacted) {
      if (selectedEvents.contains(event)) {
        setState(() => selectedEvents.remove(event));
      } else {
        setState(() => selectedEvents.add(event));
      }
      selectedEvents.sort(
        (a, b) => a.originServerTs.compareTo(b.originServerTs),
      );
      if (selectMode) pageFocus.requestFocus();
    }
  }

  int? findChildIndexCallback(Key key, Map<String, int> thisEventsKeyMap) {
    // this method is called very often. As such, it has to be optimized for speed.
    if (key is! ValueKey) {
      return null;
    }
    final eventId = key.value;
    if (eventId is! String) {
      return null;
    }
    // first fetch the last index the event was at
    final index = thisEventsKeyMap[eventId];
    if (index == null) {
      return null;
    }
    // we need to +1 as 0 is the typing thing at the bottom
    return index + 1;
  }

  void onInputBarSubmitted(String _) {
    send();
    FocusScope.of(context).requestFocus(inputFocus);
  }

  void onAddPopupMenuButtonSelected(AddPopupMenuActions choice) {
    room.client.getConfig();

    switch (choice) {
      case AddPopupMenuActions.file:
        sendFileAction();
        return;
      case AddPopupMenuActions.image:
        sendFileAction(type: FileType.image);
        return;
      case AddPopupMenuActions.video:
        sendFileAction(type: FileType.video);
        return;
      case AddPopupMenuActions.poll:
        showAdaptiveBottomSheet(
          context: context,
          builder: (context) => StartPollBottomSheet(room: room),
        );
        return;
      case AddPopupMenuActions.photoCamera:
        openCameraAction();
        return;
      case AddPopupMenuActions.videoCamera:
        openVideoCameraAction();
        return;
      case AddPopupMenuActions.location:
        sendLocationAction();
        return;
      case AddPopupMenuActions.sendLater:
        sendLaterAction();
        return;
    }
  }

  /// LJ fork: schedule the composer text on the server (see scheduled_messages).
  Future<void> sendLaterAction() async {
    final text = sendController.text.trim();
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Type the message first, then right-click or hold Send to send later.',
          ),
        ),
      );
      return;
    }
    final at = await showSendLaterDialog(context);
    if (at == null || !mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: () => room.scheduleText(text, at),
    );
    if (result.error != null || !mounted) return;
    _clearDraft();
    setState(() {
      sendController.clear();
      _inputTextIsEmpty = true;
    });
  }

  Future<void> unpinEvent(String eventId) async {
    final response = await showOkCancelAlertDialog(
      context: context,
      title: L10n.of(context).unpin,
      message: L10n.of(context).confirmEventUnpin,
      okLabel: L10n.of(context).unpin,
      cancelLabel: L10n.of(context).cancel,
    );
    if (!mounted) return;
    if (response == OkCancelResult.ok) {
      final events = room.pinnedEventIds
        ..removeWhere((oldEvent) => oldEvent == eventId);
      showFutureLoadingDialog(
        context: context,
        future: () => room.setPinnedEvents(events),
      );
    }
  }

  void pinEvent() {
    final pinnedEventIds = room.pinnedEventIds;
    final selectedEventIds = selectedEvents.map((e) => e.eventId).toSet();
    final unpin =
        selectedEventIds.length == 1 &&
        pinnedEventIds.contains(selectedEventIds.single);
    if (unpin) {
      pinnedEventIds.removeWhere(selectedEventIds.contains);
    } else {
      pinnedEventIds.addAll(selectedEventIds);
    }
    showFutureLoadingDialog(
      context: context,
      future: () => room.setPinnedEvents(pinnedEventIds),
    );
  }

  Timer? _storeInputTimeoutTimer;
  Timer? _serverDraftTimer;

  void _clearDraft() {
    _storeInputTimeoutTimer?.cancel();
    _serverDraftTimer?.cancel();
    final prefs = Matrix.of(context).store;
    final ts = DateTime.now().millisecondsSinceEpoch;
    prefs.remove('draft_$roomId');
    prefs.setInt('draft_ts_$roomId', ts);
    if (room.serverDraft?.$1.isNotEmpty ?? false) room.putServerDraft('', ts);
  }

  static const Duration _storeInputTimeout = Duration(milliseconds: 500);

  double? inputBarHeight;

  void updateInputBarHeight() {
    RenderBox? renderBox;
    if (inputBarKey.currentContext?.findRenderObject() != null) {
      renderBox = inputBarKey.currentContext!.findRenderObject() as RenderBox;
    }

    final height = renderBox?.size.height ?? 72.0;
    if (height != inputBarHeight) {
      setState(() {
        inputBarHeight = height;
      });
    }
  }

  void onInputBarChanged(String text) {
    // LJ fork: ";name " turns into a saved snippet.
    if (text.endsWith(' ')) {
      if (expandSnippet(text, room.client.snippets) case final expanded?) {
        sendController.value = TextEditingValue(
          text: expanded,
          selection: TextSelection.collapsed(offset: expanded.length),
        );
        text = expanded;
      }
    }
    if (_inputTextIsEmpty != text.isEmpty) {
      setState(() {
        _inputTextIsEmpty = text.isEmpty;
      });
    }

    _storeInputTimeoutTimer?.cancel();
    _storeInputTimeoutTimer = Timer(_storeInputTimeout, () async {
      final prefs = Matrix.of(context).store;
      final ts = DateTime.now().millisecondsSinceEpoch;
      await prefs.setString('draft_$roomId', text);
      await prefs.setInt('draft_ts_$roomId', ts);
      // Server copy less often: one write per pause, not per keystroke.
      _serverDraftTimer?.cancel();
      if (!serverCopiesAllowed()) return;
      _serverDraftTimer = Timer(
        const Duration(seconds: 3),
        () => room.putServerDraft(text, ts),
      );
    });
    if (text.endsWith(' ') && Matrix.of(context).hasComplexBundles) {
      final clients = currentRoomBundle;
      for (final client in clients) {
        final prefix = client!.sendPrefix;
        if ((prefix.isNotEmpty) &&
            text.toLowerCase() == '${prefix.toLowerCase()} ') {
          setSendingClient(client);
          setState(() {
            sendController.clear();
          });
          return;
        }
      }
    }
    if (AppSettings.sendTypingNotifications.value) {
      typingCoolDown?.cancel();
      typingCoolDown = Timer(const Duration(seconds: 2), () {
        if (!mounted) return;
        typingCoolDown = null;
        currentlyTyping = false;
        room.setTyping(false);
      });
      typingTimeout ??= Timer(const Duration(seconds: 30), () {
        typingTimeout = null;
        currentlyTyping = false;
      });
      if (!currentlyTyping) {
        currentlyTyping = true;
        room.setTyping(
          true,
          timeout: const Duration(seconds: 30).inMilliseconds,
        );
      }
    }
  }

  bool _inputTextIsEmpty = true;

  bool get isArchived =>
      {Membership.leave, Membership.ban}.contains(room.membership);

  void showEventInfo([Event? event]) =>
      (event ?? selectedEvents.single).showInfoDialog(context);

  void cancelReplyEventAction() => setState(() {
    if (editEvent != null) {
      sendController.text = pendingText;
      pendingText = '';
    }
    replyEvent = null;
    editEvent = null;
  });

  void startOrJoinVideoCall() {
    Matrix.of(context).activeCallRoomId.value = room.id;
  }

  bool supportLiveKitCalls = false;

  Future<void> _cancelEditWithConfirmation() async {
    final originalText = editEvent!
        .getDisplayEvent(timeline!)
        .calcLocalizedBody(MatrixLocals(L10n.of(context)), hideReply: true);

    if (sendController.text != originalText) {
      final result = await showOkCancelAlertDialog(
        context: context,
        title: L10n.of(context).areYouSure,
        message: L10n.of(context).discardEdits,
        okLabel: L10n.of(context).ok,
        cancelLabel: L10n.of(context).cancel,
      );
      if (result == OkCancelResult.cancel) return;
    }

    cancelReplyEventAction();
  }

  late final ValueNotifier<bool> _displayChatDetailsColumn;

  Future<void> toggleDisplayChatDetailsColumn() async {
    await AppSettings.displayChatDetailsColumn.setItem(
      !_displayChatDetailsColumn.value,
    );
    _displayChatDetailsColumn.value = !_displayChatDetailsColumn.value;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Actions(
      actions: kIsWeb
          ? {}
          : <Type, Action<Intent>>{
              PasteTextIntent: CallbackAction<PasteTextIntent>(
                onInvoke: (PasteTextIntent intent) =>
                    _handleClipboardImagePaste(),
              ),
            },
      child: Row(
        children: [
          Expanded(child: ChatView(this)),
          ValueListenableBuilder(
            valueListenable: _displayChatDetailsColumn,
            builder: (context, displayChatDetailsColumn, _) =>
                !FluffyThemes.isThreeColumnMode(context) ||
                    room.membership != Membership.join ||
                    !displayChatDetailsColumn
                ? const SizedBox(height: double.infinity, width: 0)
                : Container(
                    width: FluffyThemes.columnWidth,
                    clipBehavior: Clip.hardEdge,
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(width: 1, color: theme.dividerColor),
                      ),
                    ),
                    child: ChatDetails(
                      key: ValueKey(roomId),
                      roomId: roomId,
                      embeddedCloseButton: IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: toggleDisplayChatDetailsColumn,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

enum AddPopupMenuActions {
  image,
  video,
  file,
  poll,
  photoCamera,
  videoCamera,
  location,
  sendLater,
}
