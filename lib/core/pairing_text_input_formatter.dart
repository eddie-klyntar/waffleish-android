import 'package:flutter/services.dart';

/// Adds matching delimiters, wraps a selection, and skips an existing closer.
class PairingTextInputFormatter extends TextInputFormatter {
  const PairingTextInputFormatter({required this.enabled});

  final bool enabled;

  static const _pairs = <String, String>{
    '(': ')',
    '[': ']',
    '{': '}',
    '"': '"',
    "'": "'",
    '\u0060': '\u0060',
  };

  static const _closers = <String>{')', ']', '}'};
  static const _quotes = <String>{'"', "'", '\u0060'};

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!enabled || !newValue.selection.isValid) {
      return newValue;
    }

    if (oldValue.selection.isCollapsed &&
        _isInsertingExistingCloser(oldValue, newValue)) {
      final cursor = oldValue.selection.extentOffset;
      return oldValue.copyWith(
        selection: TextSelection.collapsed(offset: cursor + 1),
        composing: newValue.composing,
      );
    }

    final selected = oldValue.selection;
    if (!selected.isCollapsed &&
        selected.isValid &&
        newValue.selection.isCollapsed &&
        newValue.text.length ==
            oldValue.text.length - (selected.end - selected.start) + 1) {
      final start = selected.start;
      final end = selected.end;
      final typed = newValue.text[start];
      final closing = _pairs[typed];
      if (closing != null &&
          newValue.text == oldValue.text.replaceRange(start, end, typed)) {
        final selectedText = oldValue.text.substring(start, end);
        final wrapped = oldValue.text.replaceRange(
          start,
          end,
          '$typed$selectedText$closing',
        );
        return TextEditingValue(
          text: wrapped,
          selection: TextSelection(
            baseOffset: start + 1,
            extentOffset: start + 1 + selectedText.length,
          ),
          composing: newValue.composing,
        );
      }
    }

    if (newValue.text.length != oldValue.text.length + 1 ||
        !newValue.selection.isCollapsed) {
      return newValue;
    }

    final cursor = newValue.selection.extentOffset;
    if (cursor <= 0 || cursor > newValue.text.length) {
      return newValue;
    }

    final typed = newValue.text[cursor - 1];
    final closing = _pairs[typed];
    if (closing == null) {
      return newValue;
    }

    final pairedText = newValue.text.replaceRange(cursor, cursor, closing);
    return TextEditingValue(
      text: pairedText,
      selection: TextSelection.collapsed(offset: cursor),
      composing: newValue.composing,
    );
  }

  bool _isInsertingExistingCloser(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cursor = oldValue.selection.extentOffset;
    if (cursor < 0 || cursor >= oldValue.text.length) {
      return false;
    }

    final typed = oldValue.text[cursor];
    if (!_closers.contains(typed) && !_quotes.contains(typed)) {
      return false;
    }

    return newValue.text == oldValue.text.replaceRange(cursor, cursor, typed) &&
        newValue.selection.extentOffset == cursor + 1;
  }
}
