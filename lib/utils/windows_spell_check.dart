import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;

import 'package:matrix/matrix.dart';

/// Windows' own spell checker (see windows/runner/spell_check.cpp): uses the
/// user's Windows language and personal dictionary.
class WindowsSpellCheckService extends SpellCheckService {
  static const _channel = MethodChannel('legacychat/spellcheck');

  /// Words added this session; filtered out right away instead of waiting
  /// for the next edit to re-check.
  static final Set<String> _added = {};

  @override
  Future<List<SuggestionSpan>?> fetchSpellCheckSuggestions(
    Locale locale,
    String text,
  ) async {
    try {
      final spans = await _channel.invokeListMethod<Map>('check', text);
      return [
        for (final s in spans ?? const <Map>[])
          if (!_added.contains(text.substring(s['start'], s['end'])))
            SuggestionSpan(
              TextRange(start: s['start'] as int, end: s['end'] as int),
              (s['suggestions'] as List).cast<String>(),
            ),
      ];
    } catch (e) {
      Logs().w('Spell check failed', e);
      return null;
    }
  }

  static Future<void> addToDictionary(String word) async {
    _added.add(word);
    await _channel.invokeMethod('add', word);
  }
}
