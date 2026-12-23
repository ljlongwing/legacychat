// SPDX-FileCopyrightText: 2026-Present LJ Longwing
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/chat_linkifiers.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore_for_file: depend_on_referenced_packages
import 'package:linkify/linkify.dart';

void main() {
  const options = LinkifyOptions(
    humanize: false,
    looseUrl: true,
    defaultToHttps: true,
  );
  List<String> links(String text) => [
    for (final e in linkify(text, options: options, linkifiers: chatLinkifiers))
      if (e is LinkableElement) e.url,
  ];

  test('a Matrix ID stays plain text', () {
    expect(links('@lindar:matrix.mylegacy.tech \tWd3PuXes'), isEmpty);
  });
  test('an email is an email link, not a web link', () {
    expect(links('mail bob@example.com today'), ['mailto:bob@example.com']);
  });
  test('dots between words are not a web address', () {
    for (final text in ['by version....you could look', 'oh....my text....']) {
      final parts = linkify(text, options: options, linkifiers: chatLinkifiers);
      expect(parts.whereType<LinkableElement>(), isEmpty);
      expect(parts.map((e) => e.text).join(), text);
    }
    expect(links('look...squareup.com/u/abc'), ['https://squareup.com/u/abc']);
    expect(links('see site.org/x/../y'), ['https://site.org/x/../y']);
  });
  test('loose and full web links still work', () {
    expect(links('pay at squareup.com/u/abc'), ['https://squareup.com/u/abc']);
    expect(links('see https://a.example.org/x'), ['https://a.example.org/x']);
  });
}
