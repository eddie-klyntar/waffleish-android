import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/editor_document.dart';
import 'package:waffleish/core/session_store.dart';

void main() {
  late Directory directory;
  late SessionStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('waffleish-session-test-');
    store = SessionStore(directory: directory);
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  test('restores unsaved notes, opened files, order and active document', () async {
    final snapshot = SessionSnapshot(
      activeIndex: 1,
      documents: const [
        EditorDocument(
          id: 'draft-1',
          name: 'Untitled 1',
          content: 'An unsaved note\nwith multiple lines.',
          isDirty: true,
        ),
        EditorDocument(
          id: 'file-2',
          name: 'ideas.txt',
          content: 'Opened file contents',
          uri: 'content://provider/document/2',
          isDirty: true,
        ),
        EditorDocument(
          id: 'file-3',
          name: 'archive.txt',
          content: 'A previously saved document',
          uri: 'content://provider/document/3',
        ),
      ],
    );

    await store.save(snapshot);
    final restored = await store.restore();

    expect(restored, isNotNull);
    expect(restored!.activeIndex, 1);
    expect(restored.documents, hasLength(3));
    expect(restored.documents[0].content, 'An unsaved note\nwith multiple lines.');
    expect(restored.documents[0].isDirty, isTrue);
    expect(restored.documents[1].name, 'ideas.txt');
    expect(restored.documents[1].uri, 'content://provider/document/2');
    expect(restored.documents[1].content, 'Opened file contents');
    expect(restored.documents[2].name, 'archive.txt');
  });

  test('queued writes preserve the newest complete session', () async {
    final older = SessionSnapshot(
      activeIndex: 0,
      documents: const [
        EditorDocument(id: 'draft', name: 'Untitled 1', content: 'older text'),
      ],
    );
    final newer = SessionSnapshot(
      activeIndex: 0,
      documents: const [
        EditorDocument(id: 'draft', name: 'Untitled 1', content: 'latest text'),
      ],
    );

    await Future.wait([store.save(older), store.save(newer)]);
    final restored = await store.restore();

    expect(restored!.documents.single.content, 'latest text');
  });

  test('recovers a complete pending snapshot when the main file is damaged', () async {
    await directory.create(recursive: true);
    final mainFile = File('${directory.path}/waffleish-session.json');
    await mainFile.writeAsString('{broken json');
    final pendingFile = File('${mainFile.path}.tmp');
    await pendingFile.writeAsString(
      '{"schemaVersion":1,"activeIndex":0,"documents":['
      '{"id":"recovery","name":"Untitled 1","content":"recovered draft"}]}',
    );

    final restored = await store.restore();

    expect(restored, isNotNull);
    expect(restored!.documents.single.content, 'recovered draft');
  });

  test('returns null when no session has been saved', () async {
    expect(await store.restore(), isNull);
  });
}
