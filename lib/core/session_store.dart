import 'dart:convert';
import 'dart:io';

import 'editor_document.dart';

/// A durable snapshot of every open document and the active document index.
class SessionSnapshot {
  SessionSnapshot({
    required List<EditorDocument> documents,
    required this.activeIndex,
  }) : documents = List<EditorDocument>.unmodifiable(documents);

  final List<EditorDocument> documents;
  final int activeIndex;

  Map<String, Object?> toJson() => {
        'schemaVersion': 1,
        'activeIndex': activeIndex,
        'documents': documents.map((document) => document.toJson()).toList(),
      };

  factory SessionSnapshot.fromJson(Map<String, dynamic> json) {
    final rawDocuments = json['documents'];
    if (rawDocuments is! List) {
      throw const FormatException('Session is missing its documents list.');
    }

    final documents = rawDocuments.map((item) {
      if (item is! Map) {
        throw const FormatException('Session contains an invalid document.');
      }
      return EditorDocument.fromJson(Map<String, Object?>.from(item));
    }).toList(growable: false);

    final rawIndex = json['activeIndex'];
    final requestedIndex = rawIndex is int ? rawIndex : 0;
    final activeIndex = documents.isEmpty
        ? 0
        : requestedIndex.clamp(0, documents.length - 1) as int;

    return SessionSnapshot(
      documents: documents,
      activeIndex: activeIndex,
    );
  }
}

/// Stores session snapshots in the app-private support directory.
///
/// Each write is serialized and committed by renaming a fully flushed
/// temporary file over the previous snapshot. If Android terminates the app
/// between the flush and rename, restore compares both complete snapshots
/// and chooses the newest one.
class SessionStore {
  SessionStore({required this.directory});

  final Directory directory;

  Future<void> _writeQueue = Future<void>.value();
  int _generation = 0;

  File get _sessionFile => File('${directory.path}/waffleish-session.json');

  File get _temporaryFile => File('${_sessionFile.path}.tmp');

  Future<void> save(SessionSnapshot snapshot) {
    final generation = ++_generation;
    final savedAtMicros = DateTime.now().microsecondsSinceEpoch;
    final contents = jsonEncode({
      'formatVersion': 1,
      'savedAtMicros': savedAtMicros,
      'generation': generation,
      'session': snapshot.toJson(),
    });

    final write = _writeQueue.then((_) async {
      await directory.create(recursive: true);
      await _temporaryFile.writeAsString(contents, flush: true);
      await _temporaryFile.rename(_sessionFile.path);
    });

    // Keep the queue usable after a failed write while still returning the
    // original future so the caller can log the failure.
    _writeQueue = write.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return write;
  }

  Future<SessionSnapshot?> restore() async {
    await _writeQueue;

    final candidates = <
        ({SessionSnapshot snapshot, int savedAtMicros, int generation})>[];

    for (final file in [_sessionFile, _temporaryFile]) {
      try {
        if (!await file.exists()) {
          continue;
        }

        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) {
          continue;
        }

        final data = Map<String, dynamic>.from(decoded);
        final rawSession = data['session'];
        if (rawSession is Map) {
          candidates.add((
            snapshot: SessionSnapshot.fromJson(
              Map<String, dynamic>.from(rawSession),
            ),
            savedAtMicros: data['savedAtMicros'] is int
                ? data['savedAtMicros'] as int
                : 0,
            generation:
                data['generation'] is int ? data['generation'] as int : 0,
          ));
        } else {
          // Accept the original 0.1.0/0.1.1 snapshot format.
          candidates.add((
            snapshot: SessionSnapshot.fromJson(data),
            savedAtMicros: 0,
            generation: 0,
          ));
        }
      } catch (_) {
        // Ignore an incomplete/corrupt candidate and inspect the other one.
      }
    }

    if (candidates.isEmpty) {
      return null;
    }

    candidates.sort((a, b) {
      final byTimestamp = b.savedAtMicros.compareTo(a.savedAtMicros);
      return byTimestamp != 0
          ? byTimestamp
          : b.generation.compareTo(a.generation);
    });
    return candidates.first.snapshot;
  }
}
