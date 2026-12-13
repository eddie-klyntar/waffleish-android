import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/editor_history.dart';

TextEditingValue _value(String text, int offset) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );

void main() {
  test('groups consecutive characters within a word into one undo step', () {
    final history = EditorHistory();
    final start = DateTime.utc(2026);
    history.reset(_value('', 0));

    history.record(_value('h', 1), timestamp: start);
    history.record(_value('he', 2),
        timestamp: start.add(const Duration(milliseconds: 100)));
    history.record(_value('hel', 3),
        timestamp: start.add(const Duration(milliseconds: 200)));

    expect(history.length, 2);
    expect(history.undo()!.text, '');
    expect(history.canRedo, isTrue);
  });

  test('whitespace separates typing groups', () {
    final history = EditorHistory();
    final start = DateTime.utc(2026);
    history.reset(_value('', 0));
    history.record(_value('h', 1), timestamp: start);
    history.record(_value('hi', 2),
        timestamp: start.add(const Duration(milliseconds: 100)));
    history.record(_value('hi ', 3),
        timestamp: start.add(const Duration(milliseconds: 200)));
    history.record(_value('hi t', 4),
        timestamp: start.add(const Duration(milliseconds: 300)));
    history.record(_value('hi te', 5),
        timestamp: start.add(const Duration(milliseconds: 400)));

    expect(history.length, 4);
    expect(history.undo()!.text, 'hi ');
  });

  test('groups repeated backspaces', () {
    final history = EditorHistory();
    final start = DateTime.utc(2026);
    history.reset(_value('word', 4));
    history.record(_value('wor', 3), timestamp: start);
    history.record(_value('wo', 2),
        timestamp: start.add(const Duration(milliseconds: 100)));

    expect(history.length, 2);
    expect(history.undo()!.text, 'word');
  });

  test('explicit operations create separate undo boundaries', () {
    final history = EditorHistory();
    final start = DateTime.utc(2026);
    history.reset(_value('hello', 5));
    history.record(
      _value('hello world', 11),
      forceNewGroup: true,
      timestamp: start,
    );
    history.record(
      _value('hello world!', 12),
      timestamp: start.add(const Duration(milliseconds: 100)),
    );

    expect(history.undo()!.text, 'hello world');
    expect(history.undo()!.text, 'hello');
  });

  test('redo is cleared when a new edit branches from an undone state', () {
    final history = EditorHistory();
    final start = DateTime.utc(2026);
    history.reset(_value('', 0));
    history.record(_value('a', 1), forceNewGroup: true, timestamp: start);
    history.record(
      _value('ab', 2),
      forceNewGroup: true,
      timestamp: start.add(const Duration(seconds: 1)),
    );
    expect(history.undo()!.text, 'a');
    history.record(
      _value('ac', 2),
      forceNewGroup: true,
      timestamp: start.add(const Duration(seconds: 2)),
    );

    expect(history.canRedo, isFalse);
    expect(history.redo(), isNull);
  });

  test('history is bounded and restores cursor selection', () {
    final history = EditorHistory(maxEntries: 3);
    history.reset(_value('', 0));
    for (var index = 1; index <= 5; index++) {
      history.record(
        _value('x' * index, index),
        forceNewGroup: true,
        timestamp: DateTime.utc(2026).add(Duration(seconds: index)),
      );
    }

    expect(history.length, 3);
    expect(history.undo()!.selection.extentOffset, 4);
    history.updateSelection(const TextSelection.collapsed(offset: 2));
    expect(history.currentValue!.selection.extentOffset, 2);
  });
}
