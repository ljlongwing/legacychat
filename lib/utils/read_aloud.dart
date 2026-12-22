import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/always_notify.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/merged_contacts.dart';
import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: Android text-to-speech, e.g. for listening while driving.
abstract class ReadAloud {
  static const _channel = MethodChannel(
    'io.github.ljlongwing.legacychat/speak',
  );

  static bool isReadable(Event e, String? me) =>
      e.senderId != me &&
      {EventTypes.Message, EventTypes.Sticker}.contains(e.type);

  /// How to say [e]'s sender: Edit contact's "Pronounce as", else the phone
  /// contact's phonetic name (Android), else the display name.
  static Future<String> spokenName(Event e) async {
    final client = e.room.client;
    final display = e.senderFromMemoryOrFallback.calcDisplayname();
    final dmId = e.room.isDirectChat
        ? e.room.id
        : client.getDirectChatFromUserId(e.senderId);
    final own = dmId == null
        ? ''
        : client.getRoomById(dmId)?.contactPronounce ?? '';
    if (own.isNotEmpty) return own;
    try {
      final phonetic = await _channel.invokeMethod<String>('phonetic', {
        'number': client.dialableNumberFor(e.senderId),
        'name': display,
      });
      if (phonetic != null && phonetic.isNotEmpty) return phonetic;
    } catch (_) {} // no contacts permission / not Android
    return display;
  }

  /// "Ang, 2:14 PM, running late". [timeline] resolves edits; [name] from
  /// [spokenName].
  static String describe(
    BuildContext context,
    Event e,
    Timeline timeline, {
    String? name,
  }) {
    final l10n = L10n.of(context);
    return [
      e.senderId == e.room.client.userID
          ? l10n.you
          : name ?? e.senderFromMemoryOrFallback.calcDisplayname(),
      TimeOfDay.fromDateTime(e.originServerTs).format(context),
      speakableLinks(
        e
            .getDisplayEvent(timeline)
            .calcLocalizedBody(
              MatrixLocals(l10n),
              hideReply: true,
              plaintextBody: true,
              removeMarkdown: true,
            ),
      ),
    ].join(', ');
  }

  static final _url = RegExp(
    r'\b(?:https?://|www\.)[^\s<>"]*[^\s<>".,!?;:)\]]',
    caseSensitive: false,
  );

  /// Web addresses become "link to facebook.com": nobody wants the path spelled out.
  static String speakableLinks(String text) => text.replaceAllMapped(_url, (m) {
    final raw = m[0]!;
    final host = Uri.tryParse(
      raw.toLowerCase().startsWith('www.') ? 'https://$raw' : raw,
    )?.host;
    if (host == null || host.isEmpty) return 'a link';
    return 'link to ${host.replaceFirst(RegExp(r'^www\.'), '')}';
  });

  /// Speaks [texts] with a "Stop" snackbar; returns when done or stopped.
  static Future<void> speak(BuildContext context, List<String> texts) async {
    final messenger = ScaffoldMessenger.of(context);
    if (texts.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No unread messages to read')),
      );
      return;
    }
    final bar = messenger.showSnackBar(
      SnackBar(
        duration: const Duration(days: 1),
        content: Text(
          'Reading ${texts.length} message${texts.length == 1 ? '' : 's'} aloud…',
        ),
        action: SnackBarAction(label: 'Stop', onPressed: () {}),
      ),
    );
    // Any way the bar goes away (Stop, swipe, leaving the screen) stops speech.
    unawaited(bar.closed.then((_) => _channel.invokeMethod('stop')));
    try {
      await _channel.invokeMethod('speak', texts);
    } on PlatformException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message ?? e.code)));
    } finally {
      bar.close();
    }
  }

  /// Reads a chat's unread messages (from others) without opening it, so
  /// nothing is marked read. [rooms] = one chat, or every room of a merged one.
  static Future<void> readUnread(BuildContext context, List<Room> rooms) async {
    final found = <(Event, Timeline)>[];
    final timelines = <Timeline>[];
    try {
      for (final room in rooms) {
        if (!room.hasNewMessages || room.fullyRead.isEmpty) continue;
        final timeline = await room.getTimeline();
        timelines.add(timeline);
        // shortcut: gives up after 5 history pages (~150+ msgs) and reads
        // what's loaded; raise if long backlogs get cut short.
        for (var i = 0; i < 5; i++) {
          if (timeline.events.any((e) => e.eventId == room.fullyRead) ||
              !timeline.canRequestHistory) {
            break;
          }
          await timeline.requestHistory();
        }
        for (final e in timeline.events) {
          if (e.eventId == room.fullyRead) break;
          if (isReadable(e, room.client.userID)) found.add((e, timeline));
        }
      }
      found.sort((a, b) => a.$1.originServerTs.compareTo(b.$1.originServerTs));
      final names = [for (final (e, _) in found) await spokenName(e)];
      if (!context.mounted) return;
      await speak(context, [
        for (final (i, (e, t)) in found.indexed)
          describe(context, e, t, name: names[i]),
      ]);
    } finally {
      for (final t in timelines) {
        t.cancelSubscriptions();
      }
    }
  }

  static Set<String> get _autoReadRooms => {
    ...(jsonDecode(AppSettings.autoReadRooms.value) as List).cast<String>(),
  };

  static bool isAutoRead(Room room) =>
      AppSettings.autoReadAloud.value || _autoReadRooms.contains(room.id);

  static bool isAutoReadChat(Room room) => _autoReadRooms.contains(room.id);

  /// Turns per-chat auto-read on/off for [rooms] (a merged contact = all).
  static Future<void> setAutoRead(List<Room> rooms, bool on) {
    final ids = _autoReadRooms;
    for (final r in rooms) {
      on ? ids.add(r.id) : ids.remove(r.id);
    }
    return AppSettings.autoReadRooms.setItem(jsonEncode(ids.toList()));
  }

  /// Called for each new notified message; queued behind anything speaking.
  static Future<void> autoRead(Event event, L10n l10n) async {
    if (!isAutoRead(event.room) || event.type == EventTypes.Encrypted) return;
    if (!event.room.alwaysNotify &&
        !AppSettings.autoReadInDnd.value &&
        await _channel
                .invokeMethod<bool>('dnd', event.room.id)
                .catchError((_) => false) ==
            true) {
      return;
    }
    final sender = await spokenName(event);
    final where = event.room.isDirectChat || !AppSettings.autoReadChatName.value
        ? sender
        : '$sender in ${event.room.getLocalizedDisplayname(MatrixLocals(l10n))}';
    final body = speakableLinks(
      event.calcLocalizedBody(
        MatrixLocals(l10n),
        plaintextBody: true,
        hideReply: true,
        hideEdit: true,
        removeMarkdown: true,
      ),
    );
    try {
      // Parts are spoken with a pause between them, and after the message.
      await _channel.invokeMethod('enqueue', [
        if (AppSettings.autoReadSender.value) where,
        body,
      ]);
    } catch (e) {
      Logs().w('Auto read aloud failed', e);
    }
  }
}
