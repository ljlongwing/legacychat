/// Words of a search query, the way the search service splits them.
List<String> searchTerms(String? query) => [
  for (final m in RegExp(
    r'[\p{L}\p{N}]+',
    unicode: true,
  ).allMatches(query ?? ''))
    m[0]!.toLowerCase(),
];

/// Ranges (start, end) of words in [text] that start with one of [terms]
/// (prefix match, like the search), merged and sorted.
List<(int, int)> highlightRanges(String text, List<String> terms) {
  final ranges = <(int, int)>[];
  for (final term in terms) {
    final re = RegExp(
      r'(?<![\p{L}\p{N}])' + RegExp.escape(term) + r'[\p{L}\p{N}]*',
      unicode: true,
      caseSensitive: false,
    );
    for (final m in re.allMatches(text)) {
      ranges.add((m.start, m.end));
    }
  }
  ranges.sort((a, b) => a.$1.compareTo(b.$1));
  final merged = <(int, int)>[];
  for (final r in ranges) {
    if (merged.isNotEmpty && r.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, r.$2 > last.$2 ? r.$2 : last.$2));
    } else {
      merged.add(r);
    }
  }
  return merged;
}
