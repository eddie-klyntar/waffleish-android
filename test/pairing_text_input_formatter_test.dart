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

  test('wraps the selected text and preserves the inner selection', () {
    const oldValue = TextEditingValue(
      text: 'hello',
      selection: TextSelection(baseOffset: 1, extentOffset: 4),
    );
    const newValue = TextEditingValue(
      text: 'h(o',
      selection: TextSelection.collapsed(offset: 2),
    );

    final result = formatter.formatEditUpdate(oldValue, newValue);
    expect(result.text, 'h(ell)o');
    expect(result.selection, const TextSelection(
      baseOffset: 2,
      extentOffset: 5,
    ));
  });

  test('skips an existing closing bracket instead of duplicating it', () {
    const oldValue = TextEditingValue(
      text: '()',
      selection: TextSelection.collapsed(offset: 1),
    );
    const newValue = TextEditingValue(
      text: '())',
      selection: TextSelection.collapsed(offset: 2),
    );

    final result = formatter.formatEditUpdate(oldValue, newValue);
    expect(result.text, '()');
    expect(result.selection.extentOffset, 2);
  });

  test('skips an existing quote', () {
    const oldValue = TextEditingValue(
      text: '""',
      selection: TextSelection.collapsed(offset: 1),
    );
    const newValue = TextEditingValue(
      text: '"""',
      selection: TextSelection.collapsed(offset: 2),
    );

    final result = formatter.formatEditUpdate(oldValue, newValue);
    expect(result.text, '""');
    expect(result.selection.extentOffset, 2);
  });

  test('does not pair when disabled', () {
    const disabled = PairingTextInputFormatter(enabled: false);
    const result = TextEditingValue(
      text: '[',
      selection: TextSelection.collapsed(offset: 1),
    );
    expect(disabled.formatEditUpdate(TextEditingValue.empty, result).text, '[');
  });
}
