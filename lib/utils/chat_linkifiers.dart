// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: loose links (squareup.com/u/... without https://) also matched
// "@user:server" and "bob@example.com" as web addresses ("https://@lindar:...").
// Anything with an @ and no "://" goes back to text, so emails become email
// links and Matrix IDs stay plain.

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
      else
        e,
  ];
}
