import 'package:flutter/services.dart';

import 'smart_completion.dart';

/// Inserts a matching closing tag after a newly typed > in markup files.
///
/// The formatter is conservative: it only responds to a single typed
/// character, skips void/self-closing elements and avoids duplicate closers.
class MarkupTagAutoCloseFormatter extends TextInputFormatter {
  const MarkupTagAutoCloseFormatter({
    required this.documentName,
    required this.enabled,
  });

  final String documentName;
  final bool enabled;

  static const _voidElements = <String>{
    'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link',
    'meta', 'param', 'source', 'track', 'wbr',
  };

  bool _hasUnclosedQuote(String attributes) {
    String? activeQuote;
    for (final character in attributes.split('')) {
      if (activeQuote == null && (character == '"' || character == "'")) {
        activeQuote = character;
      } else if (activeQuote == character) {
        activeQuote = null;
      }
    }
    return activeQuote != null;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!enabled || !SmartCompletion.supportsMarkup(documentName)) {
      return newValue;
    }
    if (!oldValue.selection.isValid ||
        !oldValue.selection.isCollapsed ||
        !newValue.selection.isValid ||
        !newValue.selection.isCollapsed ||
        (oldValue.composing.isValid && !oldValue.composing.isCollapsed) ||
        (newValue.composing.isValid && !newValue.composing.isCollapsed)) {
      return newValue;
    }

    final oldCursor = oldValue.selection.extentOffset;
    final newCursor = newValue.selection.extentOffset;
    if (newCursor != oldCursor + 1 ||
        newCursor <= 0 ||
        newValue.text[newCursor - 1] != '>' ||
        oldValue.text.replaceRange(oldCursor, oldCursor, '>') != newValue.text) {
      return newValue;
    }

    final beforeCursor = newValue.text.substring(0, newCursor);
    final tag = RegExp(r'<([A-Za-z][A-Za-z0-9:_-]*)\b([^<>]*)>$')
        .firstMatch(beforeCursor);
    if (tag == null) return newValue;

    final name = tag.group(1)!;
    final attributes = tag.group(2)!;
    final lowerName = name.toLowerCase();
    if (_hasUnclosedQuote(attributes) ||
        attributes.trimRight().endsWith('/') ||
        _voidElements.contains(lowerName)) {
      return newValue;
    }

    final closingTag = '</$name>';
    final afterCursor = newValue.text.substring(newCursor);
    if (afterCursor.toLowerCase().startsWith(closingTag.toLowerCase())) {
      return newValue;
    }

    return newValue.copyWith(
      text: '${newValue.text.substring(0, newCursor)}'
          '$closingTag${newValue.text.substring(newCursor)}',
      selection: TextSelection.collapsed(offset: newCursor),
      composing: TextRange.empty,
    );
  }
}
