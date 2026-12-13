import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/editor_document.dart';

void main() {
  test('document survives a JSON round trip with its file format metadata', () {
    const original = EditorDocument(
      id: 'doc-1',
      name: 'notes.txt',
      content: 'Hello\nWaffleish',
      uri: 'content://provider/document/1',
      parentUri: 'content://provider/tree/primary%3ADocuments',
      encoding: 'utf16Le',
      lineEnding: 'crlf',
      hasBom: true,
      selectionBaseOffset: 4,
      selectionExtentOffset: 9,
      isDirty: true,
    );

    final restored = EditorDocument.fromJson(original.toJson());
    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(restored.content, original.content);
    expect(restored.uri, original.uri);
    expect(restored.parentUri, original.parentUri);
    expect(restored.encoding, 'utf16Le');
    expect(restored.lineEnding, 'crlf');
    expect(restored.hasBom, isTrue);
    expect(restored.selectionBaseOffset, 4);
    expect(restored.selectionExtentOffset, 9);
    expect(restored.isDirty, isTrue);
  });

  test('reads a pre-0.3.0 session without file format metadata', () {
    final restored = EditorDocument.fromJson({
      'id': 'legacy',
      'name': 'legacy.txt',
      'content': 'old draft',
      'uri': null,
      'isDirty': false,
    });

    expect(restored.encoding, 'utf8');
    expect(restored.lineEnding, 'lf');
    expect(restored.hasBom, isFalse);
    expect(restored.selectionBaseOffset, isNull);
    expect(restored.selectionExtentOffset, isNull);
    expect(restored.parentUri, isNull);
  });

  test('copyWith can clear document source and parent URIs', () {
    const original = EditorDocument(
      id: 'a',
      name: 'a.txt',
      content: '',
      uri: 'old',
      parentUri: 'tree',
    );

    final cleared = original.copyWith(clearUri: true, clearParentUri: true);
    expect(cleared.uri, isNull);
    expect(cleared.parentUri, isNull);
  });
}
