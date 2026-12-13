import 'package:flutter/services.dart';

enum _EditKind { insertion, deletion }

/// Bounded, per-document undo/redo history for plain-text editing.
///
/// Consecutive single-character insertions within the same word and repeated
/// backspaces are grouped into one undo step. Explicit editor commands can
/// force a new step so paste, replace and suggestion insertion stay atomic.
class EditorHistory {
  EditorHistory({this.maxEntries = 400}) {
    if (maxEntries < 2) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'Must be at least 2.');
    }
  }

  final int maxEntries;
  final List<TextEditingValue> _entries = [];
  int _index = 0;
  DateTime? _lastEditAt;
  _EditKind? _lastEditKind;

  bool get canUndo => _entries.isNotEmpty && _index > 0;
  bool get canRedo => _entries.isNotEmpty && _index < _entries.length - 1;
  TextEditingValue? get currentValue =>
      _entries.isEmpty ? null : _entries[_index];
  int get length => _entries.length;

  void reset(TextEditingValue value) {
    _entries
      ..clear()
      ..add(_withoutComposing(value));
    _index = 0;
    _lastEditAt = null;
    _lastEditKind = null;
  }

  /// Updates only the current snapshot's selection, not the undo history.
  void updateSelection(TextSelection selection) {
    if (_entries.isEmpty) {
      return;
    }
    final current = _entries[_index];
    if (selection.isValid &&
        selection.start >= 0 &&
        selection.end <= current.text.length) {
      _entries[_index] = current.copyWith(selection: selection);
    }
  }

  void record(
    TextEditingValue value, {
    bool forceNewGroup = false,
    DateTime? timestamp,
  }) {
    final next = _withoutComposing(value);
    if (_entries.isEmpty) {
      reset(next);
      return;
    }

    final current = _entries[_index];
    if (current.text == next.text &&
        current.selection == next.selection) {
      return;
    }

    if (_index < _entries.length - 1) {
      _entries.removeRange(_index + 1, _entries.length);
    }

    final now = timestamp ?? DateTime.now();
    final kind = _editKind(current, next);
    final shouldGroup = !forceNewGroup &&
        kind != null &&
        kind == _lastEditKind &&
        _lastEditAt != null &&
        !now.isBefore(_lastEditAt!) &&
        now.difference(_lastEditAt!) <= const Duration(milliseconds: 700) &&
        _canCoalesce(current, next, kind);

    if (shouldGroup) {
      _entries[_index] = next;
    } else {
      _entries.add(next);
      _index++;
      if (_entries.length > maxEntries) {
        _entries.removeAt(0);
        _index--;
      }
    }

    // An explicit operation is a boundary on both sides. The next keystroke
    // must not be merged into the paste/replace/suggestion undo step.
    if (forceNewGroup) {
      _lastEditAt = null;
      _lastEditKind = null;
    } else {
      _lastEditAt = now;
      _lastEditKind = kind;
    }
  }

  TextEditingValue? undo() {
    if (!canUndo) {
      return null;
    }
    _index--;
    _lastEditAt = null;
    _lastEditKind = null;
    return _entries[_index];
  }

  TextEditingValue? redo() {
    if (!canRedo) {
      return null;
    }
    _index++;
    _lastEditAt = null;
    _lastEditKind = null;
    return _entries[_index];
  }

  static TextEditingValue _withoutComposing(TextEditingValue value) =>
      TextEditingValue(
        text: value.text,
        selection: value.selection,
        composing: TextRange.empty,
      );

  static _EditKind? _editKind(
    TextEditingValue before,
    TextEditingValue after,
  ) {
    if (!before.selection.isValid ||
        !after.selection.isValid ||
        !before.selection.isCollapsed ||
        !after.selection.isCollapsed) {
      return null;
    }

    final oldText = before.text;
    final newText = after.text;
    var prefix = 0;
    final maxPrefix =
        oldText.length < newText.length ? oldText.length : newText.length;
    while (prefix < maxPrefix &&
        oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }

    var suffix = 0;
    while (suffix < oldText.length - prefix &&
        suffix < newText.length - prefix &&
        oldText.codeUnitAt(oldText.length - suffix - 1) ==
            newText.codeUnitAt(newText.length - suffix - 1)) {
      suffix++;
    }

    final removedLength = oldText.length - prefix - suffix;
    final insertedLength = newText.length - prefix - suffix;

    if (removedLength == 0 &&
        insertedLength == 1 &&
        before.selection.extentOffset == prefix &&
        after.selection.extentOffset == prefix + insertedLength) {
      final inserted = newText.substring(prefix, prefix + insertedLength);
      if (inserted.trim().isNotEmpty && !inserted.contains('\n')) {
        return _EditKind.insertion;
      }
    }

    if (insertedLength == 0 &&
        removedLength == 1 &&
        after.selection.extentOffset == prefix) {
      final isBackspace =
          before.selection.extentOffset == prefix + removedLength;
      final isForwardDelete = before.selection.extentOffset == prefix;
      if (isBackspace || isForwardDelete) {
        return _EditKind.deletion;
      }
    }

    return null;
  }

  static bool _canCoalesce(
    TextEditingValue before,
    TextEditingValue after,
    _EditKind kind,
  ) {
    if (kind == _EditKind.insertion) {
      final prefix = _commonPrefixLength(before.text, after.text);
      final inserted = after.text.substring(prefix, after.selection.extentOffset);
      if (inserted.isEmpty || inserted.trim().isEmpty) {
        return false;
      }
      final caret = before.selection.extentOffset;
      return caret == prefix &&
          (caret == 0 || !_isWhitespace(before.text[caret - 1]));
    }
    return true;
  }

  static int _commonPrefixLength(String a, String b) {
    var prefix = 0;
    final limit = a.length < b.length ? a.length : b.length;
    while (prefix < limit &&
        a.codeUnitAt(prefix) == b.codeUnitAt(prefix)) {
      prefix++;
    }
    return prefix;
  }

  static bool _isWhitespace(String character) =>
      character.trim().isEmpty;
}
