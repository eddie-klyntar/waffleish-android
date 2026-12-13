import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/markup_tag_auto_close_formatter.dart';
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

    test('prioritizes declarations and identifiers from this document', () {
      const source = '''
const renderPanel = () {};
class PanelController {}
renderPanel();
renderPanel();
''';
      final suggestions = SmartCompletion.complete(
        text: source,
        prefix: 'ren',
        cursor: source.length,
        documentName: 'editor.js',
      );
      expect(suggestions.first.label, 'renderPanel');
      expect(suggestions.first.kind, SmartCompletionKind.declaration);
      expect(
        SmartCompletion.complete(
          text: 'a completely different note',
          prefix: 'ren',
          cursor: 24,
          documentName: 'notes.txt',
        ),
        isEmpty,
      );
    });

    test('suggests markup tags only in markup-tag context', () {
      const source = '<main></main>\n<di';
      final suggestions = SmartCompletion.complete(
        text: source,
        prefix: 'di',
        cursor: source.length,
        documentName: 'index.html',
      );
      expect(suggestions.map((item) => item.label), contains('div'));
      expect(suggestions.first.kind, SmartCompletionKind.markupTag);
      expect(
        SmartCompletion.complete(
          text: source,
          prefix: 'di',
          cursor: source.length,
          documentName: 'notes.txt',
        ).map((item) => item.kind),
        everyElement(isNot(SmartCompletionKind.markupTag)),
      );
    });

    test('suggests classes from class attributes and CSS selectors', () {
      const markup = '''
<div class="panel primary-card"></div>
<style>.primary-button { color: red; }</style>
<div class="pri
''';
      final attributeSuggestions = SmartCompletion.complete(
        text: markup,
        prefix: 'pri',
        cursor: markup.lastIndexOf('pri') + 3,
        documentName: 'index.html',
      );
      expect(
        attributeSuggestions.map((item) => item.label),
        containsAll(['primary-card', 'primary-button']),
      );

      const inlineStyle = '<style>\\ndiv.primary-button { color: red; }\\n.pri';
      final inlineSuggestions = SmartCompletion.complete(
        text: inlineStyle,
        prefix: 'pri',
        cursor: inlineStyle.length,
        documentName: 'index.html',
      );
      expect(inlineSuggestions.map((item) => item.label), contains('primary-button'));

      const stylesheet = '''
.primary-button { color: red; }
.pri
''';
      final cssSuggestions = SmartCompletion.complete(
        text: stylesheet,
        prefix: 'pri',
        cursor: stylesheet.lastIndexOf('pri') + 3,
        documentName: 'site.css',
      );
      expect(cssSuggestions.first.label, 'primary-button');
      expect(cssSuggestions.first.kind, SmartCompletionKind.cssClass);
    });

    test('does not suggest a token shorter than two characters in prose', () {
      expect(
        SmartCompletion.complete(
          text: 'apple apricot',
          prefix: 'a',
          cursor: 1,
          documentName: 'notes.txt',
        ),
        isEmpty,
      );
    });

    test('finds the prefix immediately before the cursor, including hyphens', () {
      expect(SmartCompletion.prefixBeforeCursor('hello waffle', 12), 'waffle');
      expect(SmartCompletion.prefixBeforeCursor('hello primary-card', 18), 'primary-card');
      expect(SmartCompletion.prefixBeforeCursor('hello ', 6), isNull);
    });
  });

  group('MarkupTagAutoCloseFormatter', () {
    const formatter = MarkupTagAutoCloseFormatter(
      documentName: 'index.html',
      enabled: true,
    );

    TextEditingValue value(String text, int cursor) => TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: cursor),
        );

    test('inserts a closing tag and keeps the cursor inside', () {
      final result = formatter.formatEditUpdate(
        value('<div', 4),
        value('<div>', 5),
      );
      expect(result.text, '<div></div>');
      expect(result.selection.extentOffset, 5);
    });

    test('does not close void or self-closing tags', () {
      expect(
        formatter.formatEditUpdate(value('<br', 3), value('<br>', 4)).text,
        '<br>',
      );
      expect(
        formatter.formatEditUpdate(
          value('<custom/', 8),
          value('<custom/>', 9),
        ).text,
        '<custom/>',
      );
    });

    test('does not duplicate an existing matching closing tag', () {
      final result = formatter.formatEditUpdate(
        value('<div</div>', 4),
        value('<div></div>', 5),
      );
      expect(result.text, '<div></div>');
    });

    test('does not close a tag while an attribute quote is open', () {
      const opening = '<a title="x';
      final result = formatter.formatEditUpdate(
        value(opening, opening.length),
        value('$opening>', opening.length + 1),
      );
      expect(result.text, '$opening>');
    });

    test('does not run for non-markup files or when disabled', () {
      const plainText = MarkupTagAutoCloseFormatter(
        documentName: 'notes.txt',
        enabled: true,
      );
      const disabled = MarkupTagAutoCloseFormatter(
        documentName: 'index.html',
        enabled: false,
      );
      expect(
        plainText.formatEditUpdate(value('<div', 4), value('<div>', 5)).text,
        '<div>',
      );
      expect(
        disabled.formatEditUpdate(value('<div', 4), value('<div>', 5)).text,
        '<div>',
      );
    });

    test('ignores non-insertion edits', () {
      final result = formatter.formatEditUpdate(
        value('<div', 4),
        value('<div class="x">', 15),
      );
      expect(result.text, '<div class="x">');
    });
  });
}
