// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// LJ fork: loose links (squareup.com/u/... without https://) also matched
// "@user:server" and "bob@example.com" as web addresses ("https://@lindar:...").
// Anything with an @ and no "://" goes back to text, so emails become email
// links and Matrix IDs stay plain. So does "version....you": no web address
// has two dots in a row, so only what follows them can be a link.

import 'package:linkify/linkify.dart';

const chatLinkifiers = <Linkifier>[
  _FullUrlLinkifier(),
  _LooseUrlLinkifier(),
  EmailLinkifier(),
  _PhoneLinkifier(),
];

/// [url] without the punctuation of the sentence around it. A closing bracket
/// stays if the link opened it: ".../Up_(2009_film)".
String trimLinkEnd(String url) {
  while (url.isNotEmpty) {
    final last = url[url.length - 1];
    final opening = const {')': '(', ']': '[', '}': '{'}[last];
    final trim = opening == null
        ? '.,;:!?\'"’”»…'.contains(last)
        : last.allMatches(url).length > opening.allMatches(url).length;
    if (!trim) break;
    url = url.substring(0, url.length - 1);
  }
  return url;
}

/// Links with https:// run to the next space. linkify's loose pattern cuts them
/// at "(" or ",", and misses IP addresses and endings like ".photography".
class _FullUrlLinkifier extends Linkifier {
  const _FullUrlLinkifier();

  static final _url = RegExp(
    r'https?://[\p{L}\d\[][^\s<>"]*',
    caseSensitive: false,
    unicode: true,
  );

  @override
  List<LinkifyElement> parse(
    List<LinkifyElement> elements,
    LinkifyOptions options,
  ) {
    final result = <LinkifyElement>[];
    for (final e in elements) {
      if (e is! TextElement) {
        result.add(e);
        continue;
      }
      var end = 0;
      for (final m in _url.allMatches(e.text)) {
        if (m.start > end) {
          result.add(TextElement(e.text.substring(end, m.start)));
        }
        final url = trimLinkEnd(m[0]!);
        result.add(UrlElement(url));
        end = m.start + url.length;
      }
      if (end < e.text.length) result.add(TextElement(e.text.substring(end)));
    }
    return result;
  }
}

/// Phone numbers open the dialer. linkify's own one misses "(720) 555-0123"
/// and takes any eight digits.
class _PhoneLinkifier extends Linkifier {
  const _PhoneLinkifier();

  // US and Canada: area code and exchange never start with 0 or 1. Others
  // only with their +country code.
  static final _phone = RegExp(
    r'(?<![\w+$#/.\-])(?:'
    r'(?:\+?1[-.\s]?)?(?:\([2-9]\d{2}\)\s?|[2-9]\d{2}[-.\s]?)[2-9]\d{2}[-.\s]?\d{4}'
    r'|\+(?:[-.\s()]{0,2}\d){8,15}'
    r')(?![\w/\-]|[.,:]\d)',
  );

  static String _dial(String number) {
    final digits = number.replaceAll('(0)', '').replaceAll(RegExp(r'\D'), '');
    return digits.length == 10 && !number.startsWith('+')
        ? 'tel:+1$digits'
        : 'tel:+$digits';
  }

  @override
  List<LinkifyElement> parse(
    List<LinkifyElement> elements,
    LinkifyOptions options,
  ) {
    final result = <LinkifyElement>[];
    for (final e in elements) {
      if (e is! TextElement) {
        result.add(e);
        continue;
      }
      var end = 0;
      for (final m in _phone.allMatches(e.text)) {
        if (m.start > end) {
          result.add(TextElement(e.text.substring(end, m.start)));
        }
        result.add(LinkableElement(m[0], _dial(m[0]!)));
        end = m.end;
      }
      if (end < e.text.length) result.add(TextElement(e.text.substring(end)));
    }
    return result;
  }
}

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
