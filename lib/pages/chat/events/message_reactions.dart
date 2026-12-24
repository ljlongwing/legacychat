// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart' show IterableExtension;
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/ios_tapback.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/reaction_usage.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class MessageReactions extends StatelessWidget {
  final Event event;
  final Timeline timeline;

  const MessageReactions(this.event, this.timeline, {super.key});

  @override
  Widget build(BuildContext context) {
    final allReactionEvents = event.aggregatedEvents(
      timeline,
      RelationshipTypes.reaction,
    );
    final reactionMap = <String, _ReactionEntry>{};
    final client = Matrix.of(context).client;

    for (final e in allReactionEvents) {
      final key = e.content
          .tryGetMap<String, Object?>('m.relates_to')
          ?.tryGet<String>('key');
      if (key != null) {
        if (!reactionMap.containsKey(key)) {
          reactionMap[key] = _ReactionEntry(
            key: key,
            shortcode: e.content.tryGet<String>(
              'com.beeper.reaction.shortcode',
            ),
            count: 0,
            reacted: false,
            reactors: [],
          );
        }
        reactionMap[key]!.count++;
        reactionMap[key]!.newest = _later(
          reactionMap[key]!.newest,
          e.originServerTs,
        );
        reactionMap[key]!.reactors!.add(e.senderFromMemoryOrFallback);
        reactionMap[key]!.reacted |= e.senderId == e.room.client.userID;
      }
    }

    // LJ fork: iPhone tapbacks (SMS text) matched to this message.
    final tapbacks =
        tapbackIndex(timeline.events).byTarget[event.eventId] ??
        <(Event, IosTapback)>[];
    for (final (e, tb) in tapbacks) {
      final entry = reactionMap[tb.emoji] ??= _ReactionEntry(
        key: tb.emoji,
        count: 0,
        reacted: false,
        reactors: [],
      );
      entry.count++;
      entry.newest = _later(entry.newest, e.originServerTs);
      entry.reactors!.add(e.senderFromMemoryOrFallback);
    }

    final reactionList = reactionMap.values.toList();
    reactionList.sort((a, b) => b.count - a.count > 0 ? 1 : -1);
    final ownMessage = event.senderId == event.room.client.userID;
    return Wrap(
      spacing: 4.0,
      runSpacing: 4.0,
      alignment: ownMessage ? WrapAlignment.end : WrapAlignment.start,
      children: [
        ...reactionList.map(
          (r) => _Reaction(
            key: ValueKey(r.key),
            // LJ fork: a reaction that just arrived pops (once).
            popId: _popId(event.eventId, r),
            reactionKey: r.key,
            count: r.count,
            reacted: r.reacted,
            reactors: r.reactors
                ?.map(
                  (u) => u.id == client.userID
                      ? L10n.of(context).you
                      : u.calcDisplayname(),
                )
                .join(', '),
            onTap: () {
              if (r.reacted) {
                final evt = allReactionEvents.firstWhereOrNull(
                  (e) =>
                      e.senderId == e.room.client.userID &&
                      e.content.tryGetMap('m.relates_to')?['key'] == r.key,
                );
                if (evt != null) {
                  showFutureLoadingDialog(
                    context: context,
                    future: evt.removeReaction,
                  );
                }
              } else {
                event.room.sendCountedReaction(
                  event.eventId,
                  r.key,
                  shortcode: r.shortcode,
                );
              }
            },
            onLongPress: () async => await _AdaptableReactorsDialog(
              client: client,
              reactionEntry: r,
            ).show(context),
          ),
        ),
      ],
    );
  }
}

DateTime? _later(DateTime? a, DateTime b) => a == null || b.isAfter(a) ? b : a;

/// Ids of pops already played, so scrolling back doesn't replay them.
final _played = <String>{};

/// Non-null if [r] got a reaction in the last 10 seconds not yet animated.
String? _popId(String eventId, _ReactionEntry r) {
  final newest = r.newest;
  if (!AppSettings.reactionAnimations.value || newest == null) return null;
  if (DateTime.now().difference(newest) > const Duration(seconds: 10)) {
    return null;
  }
  final id = '$eventId|${r.key}|${r.count}';
  return _played.contains(id) ? null : id;
}

class _Reaction extends StatefulWidget {
  final String? popId;
  final String reactionKey;
  final int count;
  final bool? reacted;

  /// Who reacted, shown on hover (desktop; long-press lists them on touch).
  final String? reactors;
  final void Function()? onTap;
  final void Function()? onLongPress;

  const _Reaction({
    super.key,
    this.popId,
    required this.reactionKey,
    required this.count,
    required this.reacted,
    this.reactors,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  State<_Reaction> createState() => _ReactionState();
}

class _ReactionState extends State<_Reaction>
    with SingleTickerProviderStateMixin {
  late final _pop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  String get reactionKey => widget.reactionKey;
  int get count => widget.count;
  bool? get reacted => widget.reacted;
  String? get reactors => widget.reactors;
  void Function()? get onTap => widget.onTap;
  void Function()? get onLongPress => widget.onLongPress;

  @override
  void initState() {
    super.initState();
    _maybePop();
  }

  @override
  void didUpdateWidget(_Reaction old) {
    super.didUpdateWidget(old);
    if (old.popId != widget.popId) _maybePop();
  }

  void _maybePop() {
    final id = widget.popId;
    if (id == null || !_played.add(id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
      _pop.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    Widget content;
    if (reactionKey.startsWith('mxc://')) {
      content = MxcImage(
        uri: Uri.parse(reactionKey),
        width: 20,
        height: 20,
        animated: false,
        isThumbnail: false,
      );
    } else {
      var renderKey = Characters(reactionKey);
      if (renderKey.length > 10) {
        renderKey = renderKey.getRange(0, 9) + Characters('…');
      }
      content = Text(renderKey.toString(), style: TextStyle(fontSize: 14));
    }
    final chip = Badge(
      isLabelVisible: count > 1,
      label: Text(count.toString()),
      textStyle: TextStyle(fontSize: 10),
      textColor: theme.colorScheme.onPrimary,
      backgroundColor: theme.colorScheme.primary.withAlpha(200),
      child: InkWell(
        onTap: () => onTap != null ? onTap!() : null,
        onLongPress: () => onLongPress != null ? onLongPress!() : null,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.secondaryContainer,
            border: Border.all(
              color: reacted == true
                  ? theme.colorScheme.secondary
                  : theme.colorScheme.secondaryContainer,
              width: 1,
            ),
            borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
          ),
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: content,
        ),
      ),
    );
    final popped = AnimatedBuilder(
      animation: _pop,
      child: chip,
      builder: (context, child) {
        if (!_pop.isAnimating) return child!;
        final t = _pop.value;
        // Grow to 1.6× and settle back, with a few copies floating up.
        final scale =
            1 +
            0.6 * Curves.easeOut.transform(t < .3 ? t / .3 : 1) -
            0.6 * Curves.elasticOut.transform(t < .3 ? 0 : (t - .3) / .7);
        return Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Transform.scale(scale: scale, child: child),
            if (!reactionKey.startsWith('mxc://'))
              for (var i = 0; i < 5; i++)
                Positioned(
                  left: (i - 2) * 10.0 * t + 4,
                  bottom: 12 + 50 * t * (0.7 + 0.15 * (i % 3)),
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (1 - t).clamp(0, 1),
                      child: Text(
                        reactionKey,
                        style: TextStyle(fontSize: 14 + 6 * t),
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
    final names = reactors;
    if (names == null || names.isEmpty || !PlatformInfos.isDesktop) {
      return popped;
    }
    return Tooltip(message: '$names: $reactionKey', child: popped);
  }
}

class _ReactionEntry {
  String key;
  String? shortcode;
  int count;
  DateTime? newest;
  bool reacted;
  List<User>? reactors;

  _ReactionEntry({
    required this.key,
    this.shortcode,
    required this.count,
    required this.reacted,
    this.reactors,
  });
}

class _AdaptableReactorsDialog extends StatelessWidget {
  final Client? client;
  final _ReactionEntry? reactionEntry;

  const _AdaptableReactorsDialog({this.client, this.reactionEntry});

  Future<bool?> show(BuildContext context) => showDialog(
    context: context,
    builder: (context) => this,
    barrierDismissible: true,
    useRootNavigator: false,
  );

  @override
  Widget build(BuildContext context) {
    final body = SingleChildScrollView(
      child: Wrap(
        spacing: 8.0,
        runSpacing: 4.0,
        alignment: WrapAlignment.center,
        children: <Widget>[
          for (final reactor in reactionEntry!.reactors!)
            Chip(
              avatar: Avatar(
                mxContent: reactor.avatarUrl,
                name: reactor.displayName,
                client: client,
                presenceUserId: reactor.stateKey,
              ),
              label: Text(reactor.calcDisplayname()),
            ),
        ],
      ),
    );

    final title = Center(child: Text(reactionEntry!.key));

    return AlertDialog(title: title, content: body);
  }
}
