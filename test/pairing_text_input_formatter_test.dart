import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/pairing_text_input_formatter.dart';

void main() {
  const formatter = PairingTextInputFormatter(enabled: true);

  test('inserts a matching closer and keeps the cursor inside', () {
    const oldValue = TextEditingValue.empty;
    const newValue = TextEditingValue(
      text: '(',
      selection: TextSelection.collapsed(offset: 1),
    );

    final result = formatter.formatEditUpdate(oldValue, newValue);
    expect(result.text, '()');
    expect(result.selection.extentOffset, 1);
  });

  test('does not pair when disabled', () {
    const disabled = PairingTextInputFormatter(enabled: false);
    const result = TextEditingValue(
      text: '[',
      selection: TextSelection.collapsed(offset: 1),
    );
    expect(disabled.formatEditUpdate(TextEditingValue.empty, result).text, '[');
  });

  test('does not duplicate a quote already in front of the cursor', () {
    const oldValue = TextEditingValue(
      text: '"',
      selection: TextSelection.collapsed(offset: 1),
    );
    const newValue = TextEditingValue(
      text: '""',
      selection: TextSelection.collapsed(offset: 1),
    );
    expect(formatter.formatEditUpdate(oldValue, newValue).text, '""');
  });
}
