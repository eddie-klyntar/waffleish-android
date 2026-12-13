import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/text_search.dart';

void main() {
  test('finds all non-overlapping matches case-insensitively', () {
    expect(TextSearch.findAll('Apple apple APPLE', 'apple'), [0, 6, 12]);
  });

  test('find next and previous wrap around the document', () {
    const text = 'one two one';
    expect(TextSearch.findNext(text, 'one', fromOffset: 1), 8);
    expect(TextSearch.findNext(text, 'one', fromOffset: 9), 0);
    expect(TextSearch.findPrevious(text, 'one', beforeOffset: 10), 8);
    expect(TextSearch.findPrevious(text, 'one', beforeOffset: 1), 0);
    expect(TextSearch.findPrevious(text, 'one', beforeOffset: 0), 8);
  });

  test('supports case-sensitive matching', () {
    expect(
      TextSearch.findAll('Word word WORD', 'word', caseSensitive: true),
      [5],
    );
  });

  test('replace all treats replacement literally', () {
    final result = TextSearch.replaceAll(
      'cat, Cat and CAT.',
      'cat',
      r'\$&',
    );
    expect(result.text, r'\$&, \$& and \$&.');
    expect(result.replacements, 3);
  });

  test('empty query does not replace the whole document', () {
    final result = TextSearch.replaceAll('anything', '', 'x');
    expect(result.text, 'anything');
    expect(result.replacements, 0);
  });

  test('handles Unicode text without losing surrounding characters', () {
    final result = TextSearch.replaceAll('🍎 apple 🍎', 'apple', 'mango');
    expect(result.text, '🍎 mango 🍎');
    expect(result.replacements, 1);
  });
}
