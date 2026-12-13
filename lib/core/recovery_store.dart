import 'dart:convert';
import 'dart:io';

import 'session_store.dart';

/// A timestamped, restorable copy of an entire Waffleish session.
class RecoveryEntry {
  const RecoveryEntry({
    required this.id,
    required this.createdAt,
    required this.snapshot,
    this.recoveredFromPendingWrite = false,
  });

  final String id;
  final DateTime createdAt;
  final SessionSnapshot snapshot;
  final bool recoveredFromPendingWrite;
}

/// Keeps a bounded history of complete session checkpoints.
class RecoveryStore {
  RecoveryStore({
    required this.directory,
    this.maxSnapshots = 20,
    this.maxStorageBytes = 64 * 1024 * 1024,
    this.retention = const Duration(days: 30),
    this.minimumInterval = const Duration(minutes: 5),
  })  : assert(maxSnapshots > 0),
        assert(maxStorageBytes > 0),
        assert(!retention.isNegative),
        assert(!minimumInterval.isNegative);

  final Directory directory;
  final int maxSnapshots;
  final int maxStorageBytes;
  final Duration retention;
  final Duration minimumInterval;

  Future<void> _writeQueue = Future<void>.value();

  File _committedFile(String id) =>
      File('${directory.path}/recovery-$id.json');

  File _pendingFile(String id) =>
      File('${directory.path}/recovery-$id.json.tmp');

  bool _isValidId(String id) => RegExp(r'^\d+$').hasMatch(id);

  /// Creates an immutable checkpoint when the session has changed and the
  /// minimum interval has elapsed. Force bypasses the interval, not deduping.
  Future<RecoveryEntry?> checkpoint(
    SessionSnapshot snapshot, {
    DateTime? now,
    bool force = false,
  }) {
    final capturedAt = now ?? DateTime.now();
    final capturedJson = jsonEncode(snapshot.toJson());

    final write = _writeQueue.then((_) async {
      await directory.create(recursive: true);
      final entries = await _listUnlocked();
      final latest = entries.isEmpty ? null : entries.first;

      if (latest != null) {
        if (jsonEncode(latest.snapshot.toJson()) == capturedJson) {
          return null;
        }
        if (!force &&
            capturedAt.difference(latest.createdAt) < minimumInterval) {
          return null;
        }
      }

      var idValue = capturedAt.microsecondsSinceEpoch;
      while (await _committedFile('$idValue').exists() ||
          await _pendingFile('$idValue').exists()) {
        idValue++;
      }
      final id = '$idValue';
      final wrapper = jsonEncode({
        'schemaVersion': 1,
        'createdAtMicros': capturedAt.microsecondsSinceEpoch,
        'session': snapshot.toJson(),
      });

      final temporary = _pendingFile(id);
      try {
        // Preserve existing recovery points unless the new checkpoint cannot
        // be written with the storage currently available.
        await temporary.writeAsString(wrapper, flush: true);
      } on FileSystemException {
        // Remove any partial temp file before pruning older snapshots and
        // retrying. If the retry fails, existing checkpoints remain intact
        // except for the cleanup required to make room.
        if (await temporary.exists()) {
          await temporary.delete();
        }
        await _cleanupUnlocked(
          capturedAt,
          reserveBytes: utf8.encode(wrapper).length,
        );
        await temporary.writeAsString(wrapper, flush: true);
      }
      await temporary.rename(_committedFile(id).path);

      await _cleanupUnlocked(capturedAt);
      return RecoveryEntry(
        id: id,
        createdAt: capturedAt,
        snapshot: snapshot,
      );
    });

    _writeQueue = write.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return write;
  }

  /// Returns newest-first valid recovery entries.
  ///
  /// A complete pending write is promoted. Corrupt files are ignored and
  /// removed during cleanup.
  Future<List<RecoveryEntry>> list() async {
    await _writeQueue;
    await directory.create(recursive: true);
    final pendingIds = (await _listUnlocked())
        .where((entry) => entry.recoveredFromPendingWrite)
        .map((entry) => entry.id)
        .toSet();
    await _cleanupUnlocked(DateTime.now());
    final entries = await _listUnlocked();
    return List<RecoveryEntry>.unmodifiable(
      entries.map(
        (entry) => pendingIds.contains(entry.id)
            ? RecoveryEntry(
                id: entry.id,
                createdAt: entry.createdAt,
                snapshot: entry.snapshot,
                recoveredFromPendingWrite: true,
              )
            : entry,
      ),
    );
  }

  Future<RecoveryEntry?> read(String id) async {
    if (!_isValidId(id)) return null;
    final entries = await list();
    for (final entry in entries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  /// Deletes exactly one recovery entry, including any pending temp file.
  Future<bool> delete(String id) async {
    if (!_isValidId(id)) return false;
    await _writeQueue;
    var removed = false;
    for (final file in [_committedFile(id), _pendingFile(id)]) {
      if (await file.exists()) {
        await file.delete();
        removed = true;
      }
    }
    return removed;
  }

  /// Clears only Waffleish recovery entries; unrelated files are untouched.
  Future<int> clear() async {
    await _writeQueue;
    if (!await directory.exists()) return 0;
    var removed = 0;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last;
      if (!RegExp(r'^recovery-\d+\.json(?:\.tmp)?$').hasMatch(name)) {
        continue;
      }
      await entity.delete();
      removed++;
    }
    return removed;
  }

  Future<List<RecoveryEntry>> _listUnlocked() async {
    if (!await directory.exists()) return const [];
    final entriesById = <String, RecoveryEntry>{};
    final pendingFiles = <String, File>{};

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last;
      final match =
          RegExp(r'^recovery-(\d+)\.json(\.tmp)?$').firstMatch(name);
      if (match == null) continue;

      final id = match.group(1)!;
      final isPending = match.group(2) != null;
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (decoded is! Map) continue;
        final wrapper = Map<String, dynamic>.from(decoded);
        final rawSession = wrapper['session'];
        final timestamp = wrapper['createdAtMicros'];
        if (rawSession is! Map || timestamp is! int) continue;

        final entry = RecoveryEntry(
          id: id,
          createdAt: DateTime.fromMicrosecondsSinceEpoch(timestamp, isUtc: true),
          snapshot: SessionSnapshot.fromJson(
            Map<String, dynamic>.from(rawSession),
          ),
          recoveredFromPendingWrite: isPending,
        );

        final existing = entriesById[id];
        if (existing == null ||
            (existing.recoveredFromPendingWrite && !isPending)) {
          entriesById[id] = entry;
        }
        if (isPending) pendingFiles[id] = entity;
      } catch (_) {
        // Ignore corrupt/incomplete files and inspect the remaining entries.
      }
    }

    for (final entry in entriesById.values) {
      if (!entry.recoveredFromPendingWrite) continue;
      final pending = pendingFiles[entry.id];
      if (pending == null) continue;
      try {
        await pending.rename(_committedFile(entry.id).path);
      } catch (_) {
        // Still readable from the pending file on this pass.
      }
    }

    final entries = entriesById.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return entries;
  }

  Future<void> _cleanupUnlocked(
    DateTime now, {
    int reserveBytes = 0,
  }) async {
    final entries = await _listUnlocked();
    final cutoff = now.subtract(retention);
    final keep = <String>{};
    var retainedBytes = 0;
    final retainedLimit = reserveBytes > 0 ? maxSnapshots - 1 : maxSnapshots;

    for (final entry in entries) {
      if (entry.createdAt.isBefore(cutoff)) continue;
      if (keep.length >= retainedLimit) continue;

      var size = 0;
      try {
        size = await _committedFile(entry.id).length();
      } catch (_) {
        // A missing file will be ignored by the cleanup pass below.
      }
      final fitsBudget =
          retainedBytes + size + reserveBytes <= maxStorageBytes;
      // During a new write, reserve room for the incoming checkpoint before
      // pruning. During ordinary cleanup, preserve the newest valid point
      // even when that one checkpoint exceeds the configured budget.
      if (fitsBudget || (reserveBytes == 0 && keep.isEmpty)) {
        keep.add(entry.id);
        retainedBytes += size;
      }
    }

    if (!await directory.exists()) return;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? ''
          : entity.uri.pathSegments.last;
      final match =
          RegExp(r'^recovery-(\d+)\.json(?:\.tmp)?$').firstMatch(name);
      if (match == null || keep.contains(match.group(1))) continue;
      try {
        await entity.delete();
      } catch (_) {
        // A failed cleanup must never prevent the latest session from saving.
      }
    }
  }
}
