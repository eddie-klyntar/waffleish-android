import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/smart_completion.dart';

void main() {
  group('SmartCompletion', () {
    test('suggests document-local words by frequency', () {
      final suggestions = SmartCompletion.suggestions(
        'Waffleish waffleish waffleish waffleWrap waffleWidget',
        'waff',
      );
      expect(suggestions.first, 'Waffleish');
      expect(suggestions, contains('waffleWrap'));
    });

    test('does not suggest a token shorter than two characters', () {
      expect(SmartCompletion.suggestions('apple apricot', 'a'), isEmpty);
    });

    test('finds the prefix immediately before the cursor', () {
      expect(SmartCompletion.prefixBeforeCursor('hello waffle', 12), 'waffle');
      expect(SmartCompletion.prefixBeforeCursor('hello ', 6), isNull);
    });
  });
}
