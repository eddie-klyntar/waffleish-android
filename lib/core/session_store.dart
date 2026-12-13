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
/// temporary file over the previous snapshot. A killed process therefore
/// leaves either the last complete snapshot or a complete pending snapshot,
/// rather than a half-written JSON file.
class SessionStore {
  SessionStore({required this.directory});

  final Directory directory;

  Future<void> _writeQueue = Future<void>.value();

  File get _sessionFile => File('${directory.path}/waffleish-session.json');

  File get _temporaryFile => File('${_sessionFile.path}.tmp');

  Future<void> save(SessionSnapshot snapshot) {
    final contents = jsonEncode(snapshot.toJson());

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

    // Prefer the last committed snapshot. The temporary candidate is only a
    // fallback for recovery if the committed file is absent or damaged.
    for (final candidate in [_sessionFile, _temporaryFile]) {
      try {
        if (!await candidate.exists()) {
          continue;
        }
        final decoded = jsonDecode(await candidate.readAsString());
        if (decoded is! Map) {
          continue;
        }
        return SessionSnapshot.fromJson(Map<String, dynamic>.from(decoded));
      } catch (_) {
        // Try the pending snapshot if the main snapshot is damaged.
      }
    }
    return null;
  }
}
