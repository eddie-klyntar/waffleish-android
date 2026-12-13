import 'package:flutter/services.dart';

/// Inserts a matching closer after a single bracket, brace or quote character.
class PairingTextInputFormatter extends TextInputFormatter {
  const PairingTextInputFormatter({required this.enabled});

  final bool enabled;

  static const _pairs = <String, String>{
    '(': ')',
    '[': ']',
    '{': '}',
    '"': '"',
    "'": "'",
    '`': '`',
  };

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (!enabled ||
        newValue.text.length != oldValue.text.length + 1 ||
        !newValue.selection.isValid ||
        !newValue.selection.isCollapsed) {
      return newValue;
    }

    final cursor = newValue.selection.extentOffset;
    if (cursor <= 0 || cursor > newValue.text.length) return newValue;

    final typed = newValue.text[cursor - 1];
    final closing = _pairs[typed];
    if (closing == null) return newValue;

    final isQuote = typed == '"' || typed == "'" || typed == '`';
    if (isQuote && cursor < newValue.text.length && newValue.text[cursor] == closing) {
      return newValue;
    }

    final pairedText = newValue.text.replaceRange(cursor, cursor, closing);
    return TextEditingValue(
      text: pairedText,
      selection: TextSelection.collapsed(offset: cursor),
      composing: newValue.composing,
    );
  }
}
