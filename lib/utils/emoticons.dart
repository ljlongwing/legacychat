// LJ fork: turn typed text emoticons like :) and :D into emoji.

import 'package:flutter/services.dart';

const emoticons = {
  ':)': '🙂',
  ':-)': '🙂',
  ':D': '😃',
  ':-D': '😃',
  ';)': '😉',
  ';-)': '😉',
  ':(': '🙁',
  ':-(': '🙁',
  ":'(": '😢',
  ':P': '😛',
  ':p': '😛',
  ':-P': '😛',
  ':O': '😮',
  ':o': '😮',
  ':|': '😐',
  ':/': '😕',
  ':*': '😘',
  'XD': '😆',
  'xD': '😆',
  '<3': '❤️',
};

final _token = RegExp(r'(^|\s)(\S+)(?=\s|$)');

/// Replaces every whitespace-separated emoticon. Leaves text with code
/// (backticks) alone.
// shortcut: skips the whole message if it has any backtick; split on code
// spans if mixed code + emoticons ever matters.
String convertEmoticons(String text) {
  if (text.contains('`')) return text;
  return text.replaceAllMapped(
    _token,
    (m) => '${m[1]}${emoticons[m[2]] ?? m[2]}',
  );
}

/// Converts an emoticon as soon as a space or newline is typed after it.
class EmoticonFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = newValue.selection.baseOffset;
    final text = newValue.text;
    if (newValue.text.length != oldValue.text.length + 1 ||
        cursor < 1 ||
        cursor > text.length ||
        !RegExp(r'\s').hasMatch(text[cursor - 1]) ||
        text.contains('`')) {
      return newValue;
    }
    final before = text.substring(0, cursor - 1);
    final start = before.lastIndexOf(RegExp(r'\s')) + 1;
    final emoji = emoticons[before.substring(start)];
    if (emoji == null) return newValue;
    final newText = text.replaceRange(start, cursor - 1, emoji);
    final newCursor = cursor - (cursor - 1 - start) + emoji.length;
    return TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCursor),
    );
  }
}
