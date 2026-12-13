import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/editor_document.dart';

void main() {
  test('document survives a JSON round trip', () {
    const original = EditorDocument(
      id: 'doc-1',
      name: 'notes.txt',
      content: 'Hello\nWaffleish',
      uri: 'content://provider/document/1',
      isDirty: true,
    );

    final restored = EditorDocument.fromJson(original.toJson());
    expect(restored.id, original.id);
    expect(restored.name, original.name);
    expect(restored.content, original.content);
    expect(restored.uri, original.uri);
    expect(restored.isDirty, isTrue);
  });

  test('copyWith can clear a document URI', () {
    const original = EditorDocument(id: 'a', name: 'a.txt', content: '', uri: 'old');
    expect(original.copyWith(clearUri: true).uri, isNull);
  });
}
