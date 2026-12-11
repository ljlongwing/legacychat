// LJ fork: "You, Ang, Gina, +2 more" line under a group chat's name.

/// Short names for the other members: first names, but the full name when
/// two people share a first name or the name is a phone number.
List<String> shortParticipantNames(Iterable<String> displayNames) {
  final full = displayNames.map((n) => n.trim()).where((n) => n.isNotEmpty);
  String first(String n) =>
      RegExp(r'^[+\d(]').hasMatch(n) ? n : n.split(RegExp(r'\s+')).first;
  final counts = <String, int>{};
  for (final n in full) {
    counts.update(first(n), (c) => c + 1, ifAbsent: () => 1);
  }
  final names = [for (final n in full) counts[first(n)]! > 1 ? n : first(n)]
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return names;
}

/// The longest "You, A, B, +N more" that [fits]; null when not even
/// "You, A, +N more" fits (caller then shows the count instead).
String? fitParticipantNames(
  String you,
  List<String> others,
  bool Function(String text) fits,
) {
  for (var k = others.length; k >= 1; k--) {
    final rest = others.length - k;
    final text = [
      you,
      ...others.take(k),
      if (rest > 0) '+$rest more',
    ].join(', ');
    if (fits(text)) return text;
  }
  return null;
}
