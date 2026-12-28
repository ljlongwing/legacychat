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
  test('phone numbers open the dialer', () {
    const text =
        'Please call (720) 555-0123.\n\nPrefer to call? (720) 555-0123\n\n'
        'Track it: https://c.example.com/ncL-7205550123XX';
    final parts = linkify(text, options: options, linkifiers: chatLinkifiers);
    expect(parts.map((e) => e.text).join(), text);
    expect(links(text), [
      'tel:+17205550123',
      'tel:+17205550123',
      'https://c.example.com/ncL-7205550123XX',
    ]);
    for (final number in [
      '720-555-0123',
      '720.555.0123',
      '720 555 0123',
      '7205550123',
      '1-720-555-0123',
      '+1 (720) 555-0123',
      '+17205550123',
    ]) {
      expect(links('Phone:$number, thanks'), ['tel:+17205550123']);
    }
    expect(links('+44 (0)20 7946 0018'), ['tel:+442079460018']);
  });
  test('other numbers are not phone numbers', () {
    for (final text in [
      'Your code is 123456',
      'code 720-555',
      r'total $7,205,550.12',
      'on 2026-12-23 at 05:29',
      'order 1234567890',
      'tracking 1Z7205550123456784',
      'card 4205 5501 2345 6789',
      'tracking 9405511206213334271430',
      'server 192.168.100.200',
      '#7205550123',
    ]) {
      expect(
        links(text).where((l) => l.startsWith('tel:')),
        isEmpty,
        reason: text,
      );
    }
  });
}
