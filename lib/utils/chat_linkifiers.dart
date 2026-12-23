// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: loose links (squareup.com/u/... without https://) also matched
// "@user:server" and "bob@example.com" as web addresses ("https://@lindar:...").
// Anything with an @ and no "://" goes back to text, so emails become email
// links and Matrix IDs stay plain. So does "version....you": no web address
// has two dots in a row, so only what follows them can be a link.

import 'package:linkify/linkify.dart';

const chatLinkifiers = <Linkifier>[_LooseUrlLinkifier(), EmailLinkifier()];

class _LooseUrlLinkifier extends Linkifier {
  const _LooseUrlLinkifier();

  @override
  List<LinkifyElement> parse(
    List<LinkifyElement> elements,
    LinkifyOptions options,
  ) => [
    for (final e in const UrlLinkifier().parse(elements, options))
      if (e is UrlElement &&
          e.originText.contains('@') &&
          !e.originText.contains('://'))
        TextElement(e.originText)
      else if (e is UrlElement && _dots.hasMatch(e.originText))
        ..._afterDots(e.originText, options)
      else
        e,
  ];

  /// Two dots in a row in the host part of an address without "://".
  static final _dots = RegExp(r'^[^/?#:]*\.\.');

  List<LinkifyElement> _afterDots(String text, LinkifyOptions options) {
    final end = _dots.firstMatch(text)!.end;
    return [
      TextElement(text.substring(0, end)),
      ...parse([TextElement(text.substring(end))], options),
    ];
  }
}
