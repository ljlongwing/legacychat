// LJ fork: offline texts. When the phone has no data, Google Messages can't
// hand texts to the bridge, so the chat shows them straight from the phone's
// own SMS store (android LocalSms.kt) until the bridged copies arrive.

import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/utils/ios_tapback.dart';
import 'package:fluffychat/utils/phone_numbers.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

/// One text from the phone's store.
class LocalText {
  final String id;
  final bool inbound;
  final List<String> addresses;
  final String? from;
  final String body;
  final DateTime ts;

  const LocalText({
    required this.id,
    required this.inbound,
    required this.addresses,
    required this.from,
    required this.body,
    required this.ts,
  });

  factory LocalText.fromMap(Map map) => LocalText(
    id: map['id'] as String,
    inbound: map['inbound'] as bool,
    addresses: (map['addresses'] as List).cast<String>(),
    from: map['from'] as String?,
    body: map['body'] as String,
    ts: DateTime.fromMillisecondsSinceEpoch((map['ts'] as num).toInt()),
  );
}

/// Comparable form of a phone number: its last 10 digits (US numbers come as
/// +1XXXXXXXXXX, XXXXXXXXXX or 1XXXXXXXXXX); short codes stay as they are.
String smsKey(String number) {
  final digits = number.replaceAll(RegExp(r'\D'), '');
  return digits.length > 10 ? digits.substring(digits.length - 10) : digits;
}

/// Whether a text with [addresses] belongs to the chat with [roomNumbers]
/// (keys). The phone's own number is dropped; if it is unknown, a group text
/// may carry exactly one extra (own) address.
bool textBelongsTo(
  Set<String> roomNumbers,
  List<String> addresses,
  Set<String> ownNumbers,
) {
  if (roomNumbers.isEmpty) return false;
  final a = addresses.map(smsKey).where((k) => k.isNotEmpty).toSet()
    ..removeAll(ownNumbers);
  if (setEquals(a, roomNumbers)) return true;
  return ownNumbers.isEmpty &&
      roomNumbers.length >= 2 &&
      a.length == roomNumbers.length + 1 &&
      a.containsAll(roomNumbers);
}

/// Whether an offline-text notification with [tag] (set in LocalSms.kt) is from
/// the chat with [roomNumbers] (keys). A group's tag has only the sender, or
/// nothing when Android didn't say who.
bool offlineTextIsFor(
  String? tag,
  Set<String> roomNumbers, {
  required bool group,
}) {
  final prefix = group ? 'smsgroup:' : 'sms:';
  if (tag == null || !tag.startsWith(prefix)) return false;
  final number = tag.substring(prefix.length);
  return number.isEmpty ? group : roomNumbers.contains(number);
}

// The analyzer does not know \p{Extended_Pictographic}; Dart does (tested).
final _emojiOnly = RegExp(
  // ignore: valid_regexps
  r'^(?=.*\p{Extended_Pictographic})[\p{Extended_Pictographic}\p{Emoji_Component}\u200d\ufe0f]+$',
  unicode: true,
);

String _norm(String body) => body.trim().replaceAll(RegExp(r'\s+'), ' ');

/// The texts that have no bridged twin yet: same direction, same text and
/// within 15 minutes. Each bridged message cancels out one text.
List<LocalText> unmatchedTexts(
  List<LocalText> texts,
  List<({String body, bool fromMe, DateTime ts})> bridged, {
  List<DateTime> ownReactions = const [],
}) {
  // Index once by (text, direction): runs on every redraw of a chat with
  // thousands of loaded messages, so no full scan per text.
  final byKey = <(String, bool), List<int>>{};
  for (var i = 0; i < bridged.length; i++) {
    final b = bridged[i];
    (byKey[(_norm(b.body), b.fromMe)] ??= []).add(i);
  }
  final used = <int>{};
  final result = <LocalText>[];
  for (final t in texts) {
    // A reaction sent as text: the bridged copy shows it on its message, and
    // the phone's copy often differs (quotes, spacing), so never add it.
    if (parseIosTapback(t.body) != null) continue;
    // Google Messages stores a reaction you add or remove in a group text as
    // a sent text of just the emoji.
    if (!t.inbound &&
        _emojiOnly.hasMatch(t.body.trim()) &&
        ownReactions.any((r) => r.difference(t.ts).inSeconds.abs() <= 120)) {
      continue;
    }
    final candidates = byKey[(_norm(t.body), !t.inbound)] ?? const <int>[];
    final match = candidates.firstWhereOrNull(
      (i) =>
          !used.contains(i) &&
          bridged[i].ts.difference(t.ts).inMinutes.abs() <= 15,
    );
    if (match == null) {
      result.add(t);
    } else {
      used.add(match);
    }
  }
  return result;
}

abstract class LocalSms {
  static const _channel = MethodChannel('io.github.ljlongwing.legacychat/sms');

  /// Bumped whenever the phone's SMS store changes.
  static final changes = ValueNotifier<int>(0);
  static bool _listening = false;
  static Set<String>? _own;

  static bool get supported => PlatformInfos.isAndroid;
  static bool get enabled => supported && AppSettings.offlineSms.value;

  /// Bumped when an sms: link ("Message" in Contacts) wants a chat opened;
  /// get its number with [takeCompose].
  static final composeRequests = ValueNotifier<int>(0);

  static void listen() {
    if (_listening || !supported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') changes.value++;
      if (call.method == 'compose') composeRequests.value++;
    });
  }

  static void _listen() => listen();

  static Future<String?> takeCompose() async =>
      supported ? _channel.invokeMethod<String>('takeCompose') : null;

  /// Whether LegacyChat is this phone's default texting app.
  /// The phone's current texting app, e.g. com.google.android.apps.messaging.
  static Future<String?> defaultSmsPackage() async =>
      supported ? _channel.invokeMethod<String>('defaultSmsPackage') : null;

  static Future<bool> isDefaultSms() async =>
      supported && await _channel.invokeMethod<bool>('isDefaultSms') == true;

  /// Shows Android's prompt to make LegacyChat the texting app.
  static Future<void> requestDefaultSms() =>
      _channel.invokeMethod('requestDefaultSms');

  /// Android's Default apps screen (to pick another texting app).
  static Future<void> defaultAppsSettings() =>
      _channel.invokeMethod('defaultAppsSettings');

  static Future<bool> hasPermissions() async =>
      supported && await _channel.invokeMethod<bool>('hasPermissions') == true;

  static Future<void> requestPermissions() =>
      _channel.invokeMethod('requestPermissions');

  /// False only when Android says there's no working internet.
  static Future<bool> online() async {
    if (!supported) return true;
    try {
      return await _channel.invokeMethod<bool>('online') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<Set<String>> ownNumbers() async =>
      _own ??= ((await _channel.invokeListMethod<String>('ownNumbers')) ?? [])
          .map(smsKey)
          .toSet();

  static ({int change, DateTime since, List<LocalText> texts})? _cache;

  /// Reused until the phone's text store changes ([changes]), so opening
  /// another chat doesn't search the store again (a second or more).
  static Future<List<LocalText>> query(DateTime since) async {
    _listen();
    final cache = _cache;
    if (cache != null &&
        cache.change == changes.value &&
        !since.isBefore(cache.since)) {
      return cache.texts.where((t) => !t.ts.isBefore(since)).toList();
    }
    final change = changes.value;
    final list = await _channel.invokeListMethod<Map>('query', {
      'since': since.millisecondsSinceEpoch,
    });
    final texts = (list ?? []).map(LocalText.fromMap).toList();
    _cache = (change: change, since: since, texts: texts);
    return texts;
  }

  static Future<void> send(String address, String body) =>
      _channel.invokeMethod('send', {'address': address, 'body': body});

  /// Gives the native offline-text notification names to show instead of
  /// numbers: {key: name} from the SMS direct chats.
  static Future<void> cacheNames(Client client) async {
    final names = <String, String>{};
    for (final room in client.rooms) {
      if (!room.isSmsRoom || !room.isDirectChat) continue;
      final numbers = room.smsNumbers;
      if (numbers.length != 1) continue;
      names[numbers.keys.first] = room.getLocalizedDisplayname();
    }
    await AppSettings.smsNames.setItem(jsonEncode(names));
  }
}

extension LocalSmsRoom on Room {
  /// A Google Messages (SMS/RCS) portal.
  bool get isSmsRoom =>
      bridgeBotIds.any((id) => id.localpart?.startsWith('gmessages') == true);

  /// The other members' numbers: {key: number as the bridge knows it}.
  Map<String, String> get smsNumbers {
    final map = client.accountData[phoneNumbersType]?.content ?? const {};
    final ids = {
      ?directChatMatrixID,
      ...getParticipants([Membership.join, Membership.invite]).map((u) => u.id),
    }..removeAll({client.userID, ...bridgeBotIds});
    return {
      for (final id in ids)
        if (map[id] case final String n) smsKey(n): n,
    };
  }

  /// The ghost user who has [number], else null.
  String? smsSenderFor(String number) {
    final key = smsKey(number);
    final map = client.accountData[phoneNumbersType]?.content ?? const {};
    for (final e in map.entries) {
      if (e.value is String && smsKey(e.value as String) == key) return e.key;
    }
    return null;
  }

  /// A phone text shown in this chat as if it were a message.
  Event localSmsEvent(LocalText t) => Event(
    content: {'msgtype': MessageTypes.Text, 'body': t.body},
    type: EventTypes.Message,
    eventId: EventId('lj-local-${t.id}'),
    senderId: UserId(
      t.inbound
          ? (smsSenderFor(t.from ?? t.addresses.first) ??
                bridgeBotIds.firstOrNull ??
                '')
          : client.userID!,
    ),
    originServerTs: t.ts,
    room: this,
    unsigned: {localSmsFlag: true},
  );
}

const localSmsFlag = 'io.github.ljlongwing.local_sms';

extension LocalSmsEvent on Event {
  bool get isLocalSms => unsigned?[localSmsFlag] == true;
}
