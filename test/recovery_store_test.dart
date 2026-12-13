import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/editor_document.dart';
import 'package:waffleish/core/recovery_store.dart';
import 'package:waffleish/core/session_store.dart';

void main() {
  late Directory directory;
  late RecoveryStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('waffleish-recovery-');
    store = RecoveryStore(
      directory: directory,
      maxSnapshots: 4,
      retention: const Duration(days: 30),
      minimumInterval: const Duration(minutes: 5),
    );
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  SessionSnapshot session(String text, {bool dirty = true}) => SessionSnapshot(
        activeIndex: 0,
        documents: [
          EditorDocument(
            id: 'draft',
            name: 'Untitled 1',
            content: text,
            isDirty: dirty,
          ),
        ],
      );

  test('creates and restores timestamped complete session checkpoints', () async {
    final now = DateTime.utc(2026, 12, 13, 10);
    final snapshot = SessionSnapshot(
      activeIndex: 1,
      documents: const [
        EditorDocument(
          id: 'one',
          name: 'first.txt',
          content: 'first draft',
          isDirty: true,
        ),
        EditorDocument(
          id: 'two',
          name: 'second.txt',
          content: 'second document',
          uri: 'content://provider/document/2',
          encoding: 'utf16Le',
          lineEnding: 'crlf',
          hasBom: true,
          selectionBaseOffset: 4,
          selectionExtentOffset: 11,
        ),
      ],
    );

    final created = await store.checkpoint(snapshot, now: now);
    expect(created, isNotNull);
    final entries = await store.list();

    expect(entries, hasLength(1));
    expect(entries.single.id, created!.id);
    expect(entries.single.createdAt, now);
    expect(entries.single.snapshot.activeIndex, 1);
    expect(entries.single.snapshot.documents, hasLength(2));
    expect(entries.single.snapshot.documents[1].uri,
        'content://provider/document/2');
    expect(entries.single.snapshot.documents[1].encoding, 'utf16Le');
    expect(entries.single.snapshot.documents[1].lineEnding, 'crlf');
    expect(entries.single.snapshot.documents[1].hasBom, isTrue);
    expect(entries.single.snapshot.documents[1].selectionBaseOffset, 4);
    expect(entries.single.snapshot.documents[1].selectionExtentOffset, 11);
  });

  test('deduplicates identical snapshots even when forced', () async {
    final now = DateTime.utc(2026, 12, 13, 10);
    final first = await store.checkpoint(session('same'), now: now);
    final duplicate = await store.checkpoint(
      session('same'),
      now: now.add(const Duration(hours: 1)),
      force: true,
    );

    expect(first, isNotNull);
    expect(duplicate, isNull);
    expect(await store.list(), hasLength(1));
  });

  test('throttles automatic checkpoints but allows forced checkpoints', () async {
    final now = DateTime.utc(2026, 12, 13, 10);
    final first = await store.checkpoint(session('one'), now: now);
    final throttled = await store.checkpoint(
      session('two'),
      now: now.add(const Duration(minutes: 1)),
    );
    final forced = await store.checkpoint(
      session('two'),
      now: now.add(const Duration(minutes: 1)),
      force: true,
    );

    expect(first, isNotNull);
    expect(throttled, isNull);
    expect(forced, isNotNull);
    expect((await store.list()).first.snapshot.documents.single.content, 'two');
  });

  test('lists newest first and retains only the configured number', () async {
    final start = DateTime.utc(2026, 12, 1);
    for (var i = 0; i < 6; i++) {
      await store.checkpoint(
        session('draft $i'),
        now: start.add(Duration(days: i)),
        force: true,
      );
    }

    final entries = await store.list();
    expect(entries, hasLength(4));
    expect(entries.map((entry) => entry.snapshot.documents.single.content),
        ['draft 5', 'draft 4', 'draft 3', 'draft 2']);
  });

  test('respects the total storage budget while preserving the newest point',
      () async {
    final limitedStore = RecoveryStore(
      directory: directory,
      maxSnapshots: 20,
      maxStorageBytes: 6000,
      retention: const Duration(days: 30),
    );
    final start = DateTime.utc(2026, 12, 13, 10);
    await limitedStore.checkpoint(
      session(List.filled(5000, 'a').join()),
      now: start,
      force: true,
    );
    await limitedStore.checkpoint(
      session(List.filled(5000, 'b').join()),
      now: start.add(const Duration(minutes: 1)),
      force: true,
    );

    final entries = await limitedStore.list();
    expect(entries, hasLength(1));
    expect(entries.single.snapshot.documents.single.content,
        List.filled(5000, 'b').join());
  });

  test('removes expired recovery points but preserves recent ones', () async {
    final now = DateTime.utc(2026, 12, 13);
    await store.checkpoint(
      session('old'),
      now: now.subtract(const Duration(days: 40)),
      force: true,
    );
    await store.checkpoint(session('new'), now: now, force: true);

    final entries = await store.list();
    expect(entries, hasLength(1));
    expect(entries.single.snapshot.documents.single.content, 'new');
  });

  test('recovers a complete pending checkpoint after interruption', () async {
    final now = DateTime.utc(2026, 12, 13, 10);
    final snapshot = session('flushed but not renamed');
    final id = now.microsecondsSinceEpoch.toString();
    final pending = File('${directory.path}/recovery-$id.json.tmp');
    await pending.writeAsString(
      jsonEncode({
        'schemaVersion': 1,
        'createdAtMicros': now.microsecondsSinceEpoch,
        'session': snapshot.toJson(),
      }),
      flush: true,
    );

    final entries = await store.list();
    expect(entries, hasLength(1));
    expect(entries.single.id, id);
    expect(entries.single.recoveredFromPendingWrite, isTrue);
    expect(entries.single.snapshot.documents.single.content,
        'flushed but not renamed');
    expect(await File('${directory.path}/recovery-$id.json').exists(), isTrue);
    expect(await pending.exists(), isFalse);
  });

  test('ignores corrupt recovery entries without losing valid entries', () async {
    final valid = await store.checkpoint(
      session('valid'),
      now: DateTime.utc(2026, 12, 13, 10),
    );
    await File('${directory.path}/recovery-999999999.json')
        .writeAsString('{broken json');

    final entries = await store.list();
    expect(valid, isNotNull);
    expect(entries, hasLength(1));
    expect(entries.single.id, valid!.id);
  });

  test('delete and clear only affect Waffleish recovery files', () async {
    final first = await store.checkpoint(
      session('one'),
      now: DateTime.utc(2026, 12, 13, 10),
    );
    await store.checkpoint(
      session('two'),
      now: DateTime.utc(2026, 12, 13, 10, 1),
      force: true,
    );
    final unrelated = File('${directory.path}/keep-me.txt');
    await unrelated.writeAsString('do not delete');

    expect(await store.delete(first!.id), isTrue);
    expect(await store.read(first.id), isNull);
    expect(await store.clear(), 1);
    expect(await unrelated.readAsString(), 'do not delete');
    expect(await store.list(), isEmpty);
  });

  test('rejects unsafe recovery identifiers', () async {
    expect(await store.read('../session'), isNull);
    expect(await store.delete('../session'), isFalse);
  });
}
