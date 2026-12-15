import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/participant_names.dart';
import 'package:fluffychat/utils/room_bridge_extension.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// LJ fork: "5 participants: You, Ang, Gina, +2 more" under a group chat's name; the count
/// until the member list is loaded or when not even one name fits.
class ParticipantNamesText extends StatefulWidget {
  final Room room;
  final TextStyle style;

  const ParticipantNamesText(this.room, {required this.style, super.key});

  @override
  State<ParticipantNamesText> createState() => _ParticipantNamesTextState();
}

class _ParticipantNamesTextState extends State<ParticipantNamesText> {
  late Future<List<User>> _members = _load();

  Future<List<User>> _load() =>
      widget.room.requestParticipants([Membership.join, Membership.invite]);

  @override
  void didUpdateWidget(ParticipantNamesText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.room.id != widget.room.id) _members = _load();
  }

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final l10n = L10n.of(context);
    final countText = l10n.countParticipants(room.peopleCount);
    return FutureBuilder<List<User>>(
      future: _members,
      builder: (context, snapshot) {
        final bots = room.bridgeBotIds;
        final others = shortParticipantNames(
          (snapshot.data ?? const <User>[])
              .where((u) => u.id != room.client.userID && !bots.contains(u.id))
              .map((u) => u.calcDisplayname()),
        );
        if (others.isEmpty) {
          return Text(countText, maxLines: 1, style: widget.style);
        }
        return LayoutBuilder(
          builder: (context, constraints) {
            final direction = Directionality.of(context);
            final scaler = MediaQuery.textScalerOf(context);
            bool fits(String text) {
              final painter = TextPainter(
                text: TextSpan(text: '$countText: $text', style: widget.style),
                maxLines: 1,
                textDirection: direction,
                textScaler: scaler,
              )..layout();
              final ok = painter.width <= constraints.maxWidth;
              painter.dispose();
              return ok;
            }

            final names = fitParticipantNames(l10n.you, others, fits);
            return Text(
              names == null ? countText : '$countText: $names',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: widget.style,
            );
          },
        );
      },
    );
  }
}
