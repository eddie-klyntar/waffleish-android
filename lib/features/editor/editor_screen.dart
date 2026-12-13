import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saf/saf.dart';

import '../../core/appearance_store.dart';
import '../../core/appearance_catalog.dart';
import '../../core/appearance_engine.dart';
import '../appearance/appearance_studio.dart';
import '../../core/editor_document.dart';
import '../../core/editor_history.dart';
import '../../core/markup_tag_auto_close_formatter.dart';
import '../../core/pairing_text_input_formatter.dart';
import '../../core/recovery_store.dart';
import '../../core/session_store.dart';
import '../../core/smart_completion.dart';
import '../../core/text_search.dart';
import '../../core/text_file_codec.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.catalog, required this.appearance, required this.onAppearanceChanged});
  final AppearanceCatalog catalog;
  final AppearanceSelection appearance;
  final ValueChanged<AppearanceSelection> onAppearanceChanged;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver {
  final _editor = TextEditingController();
  final _focus = FocusNode();
  final _documents = <EditorDocument>[];
  final _histories = <String, EditorHistory>{};
  final _savedContents = <String, String>{};
  final _savedFormats = <String, String>{};
  Timer? _autosave;
  Timer? _autosaveMaxWait;
  SessionStore? _sessionStore;
  RecoveryStore? _recoveryStore;
  AppearanceStore? _appearanceStore;
  AppearanceSelectionStore? _appearanceSelectionStore;
  TypographySettings _typographySettings = TypographySettings();
  DateTime? _lastRecoveryCheckAt;
  int _activeIndex = 0;
  bool _smartSuggestions = true;
  bool _pairDelimiters = true;
  bool _autoCloseMarkupTags = false;
  bool _loading = true;
  List<SmartCompletionItem> _suggestions = const [];

  EditorDocument? get _active => _documents.isEmpty ? null : _documents[_activeIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _editor.addListener(_handleEditorControllerChange);
    _restoreSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _editor.removeListener(_handleEditorControllerChange);
    _cancelScheduledPersistence();
    unawaited(_persistSession(createRecoverySnapshot: true));
    _editor.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _cancelScheduledPersistence();
      unawaited(_persistSession(createRecoverySnapshot: true));
    }
  }

  EditorDocument _blankDocument() => EditorDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: 'Untitled ${_documents.length + 1}',
        content: '',
      );

  TextSelection _selectionForDocument(EditorDocument document) {
    int clampOffset(int? offset) =>
        (offset ?? document.content.length)
            .clamp(0, document.content.length)
            .toInt();
    return TextSelection(
      baseOffset: clampOffset(document.selectionBaseOffset),
      extentOffset: clampOffset(document.selectionExtentOffset),
    );
  }

  int _selectionBase(TextEditingValue value) =>
      value.selection.isValid ? value.selection.baseOffset : value.text.length;

  int _selectionExtent(TextEditingValue value) =>
      value.selection.isValid ? value.selection.extentOffset : value.text.length;

  EditorHistory _historyFor(EditorDocument document) =>
      _histories.putIfAbsent(document.id, () {
        final history = EditorHistory();
        history.reset(TextEditingValue(
          text: document.content,
          selection: _selectionForDocument(document),
        ));
        return history;
      });

  void _handleEditorControllerChange() {
    if (_loading) return;
    final document = _active;
    if (document == null || _editor.text != document.content) return;

    final selection = _editor.selection;
    _historyFor(document).updateSelection(selection);
    final previousSuggestions = _suggestions;
    _refreshSuggestions(
      document.content,
      selection,
      documentName: document.name,
    );
    final suggestionsChanged = previousSuggestions.length != _suggestions.length ||
        List.generate(
          previousSuggestions.length < _suggestions.length
              ? previousSuggestions.length
              : _suggestions.length,
          (index) =>
              previousSuggestions[index].label == _suggestions[index].label &&
              previousSuggestions[index].kind == _suggestions[index].kind,
        ).any((same) => !same);
    final base = _selectionBase(_editor.value);
    final extent = _selectionExtent(_editor.value);
    final selectionChanged = document.selectionBaseOffset != base ||
        document.selectionExtentOffset != extent;
    if (selectionChanged) {
      _documents[_activeIndex] = document.copyWith(
        selectionBaseOffset: base,
        selectionExtentOffset: extent,
      );
      _schedulePersistence();
    }
    if ((selectionChanged || suggestionsChanged) && mounted) {
      setState(() {});
    }
  }

  void _resetDocumentHistories() {
    _histories.clear();
    _savedContents.clear();
    _savedFormats.clear();
    for (final document in _documents) {
      _historyFor(document);
      if (!document.isDirty) {
        _savedContents[document.id] = document.content;
        _savedFormats[document.id] = _formatSignature(document);
      }
    }
  }

  String _formatSignature(EditorDocument document) =>
      '${document.encoding}|${document.lineEnding}|${document.hasBom}';

  bool _isDirtyAfterEdit(EditorDocument document, String content) {
    final savedContent = _savedContents[document.id];
    final savedFormat = _savedFormats[document.id];
    return savedContent == null ||
        savedFormat == null ||
        savedContent != content ||
        savedFormat != _formatSignature(document);
  }

  Future<void> _restoreSession() async {
    try {
      final directory = await getApplicationSupportDirectory();
      final store = SessionStore(directory: directory);
      _sessionStore = store;
      _recoveryStore = RecoveryStore(
        directory: Directory('${directory.path}/recovery-history'),
      );
      final appearanceDirectory = Directory('${directory.path}/appearance');
      _appearanceStore = AppearanceStore(directory: appearanceDirectory);
      _appearanceSelectionStore = AppearanceSelectionStore(directory: appearanceDirectory);
      _typographySettings = await _appearanceStore!.load();
      widget.onAppearanceChanged(await _appearanceSelectionStore!.load(widget.catalog));
      final saved = await store.restore();
      if (saved != null) {
        _documents.addAll(saved.documents);
        if (_documents.isNotEmpty) {
          _activeIndex = math.max(0, math.min(saved.activeIndex, _documents.length - 1));
        }
      }
    } catch (error) {
      debugPrint('Waffleish session restore failed: $error');
    }

    if (_documents.isEmpty) {
      final blank = _blankDocument();
      _documents.add(blank);
    }
    _resetDocumentHistories();
    _editor.value = _historyFor(_active!).currentValue!;
    _refreshSuggestions(
      _editor.text,
      _editor.selection,
      documentName: _active?.name,
    );
    if (mounted) {
      setState(() => _loading = false);
      // Persist even a newly-created blank session, so the session file is
      // always present before the first background/termination event.
      unawaited(_persistSession());
    }
  }

  SessionSnapshot _currentSessionSnapshot() => SessionSnapshot(
        documents: _documents,
        activeIndex: _activeIndex,
      );

  Future<void> _persistSession({
    bool createRecoverySnapshot = false,
  }) async {
    if (_loading || _documents.isEmpty) return;

    final snapshot = _currentSessionSnapshot();
    try {
      var store = _sessionStore;
      if (store == null) {
        final directory = await getApplicationSupportDirectory();
        store = SessionStore(directory: directory);
        _sessionStore = store;
        _recoveryStore ??= RecoveryStore(
          directory: Directory('${directory.path}/recovery-history'),
        );
      }
      await store.save(snapshot);
    } catch (error) {
      debugPrint('Waffleish session save failed: $error');
    }

    final now = DateTime.now();
    final shouldCheckRecovery = createRecoverySnapshot ||
        _lastRecoveryCheckAt == null ||
        now.difference(_lastRecoveryCheckAt!) >= const Duration(minutes: 1);
    if (shouldCheckRecovery) {
      _lastRecoveryCheckAt = now;
      try {
        final recovery = _recoveryStore;
        if (recovery != null) {
          await recovery.checkpoint(
            snapshot,
            now: now,
            force: createRecoverySnapshot,
          );
        }
      } catch (error) {
        debugPrint('Waffleish recovery checkpoint failed: $error');
        if (createRecoverySnapshot) {
          _message('Could not create a recovery point. Check available storage.');
        }
      }
    }
  }

  Future<void> _showRecoveryHistory() async {
    await _persistSession(createRecoverySnapshot: true);
    if (!mounted) return;
    final recovery = _recoveryStore;
    if (recovery == null) {
      _message('Recovery history is not available right now.');
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _RecoveryHistoryDialog(
        store: recovery,
        currentSnapshot: _currentSessionSnapshot(),
        onRestore: _restoreRecoverySnapshot,
      ),
    );
  }

  Future<void> _restoreRecoverySnapshot(SessionSnapshot snapshot) async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore recovery point?'),
        content: Text(
          'This replaces the current workspace with ${snapshot.documents.length} '
          'document(s). A recovery point of the current workspace will be kept first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (!mounted || discard != true) return;

    _cancelScheduledPersistence();
    await _persistSession(createRecoverySnapshot: true);
    if (!mounted) return;

    final restoredDocuments = snapshot.documents.toList();
    if (restoredDocuments.isEmpty) {
      restoredDocuments.add(_blankDocument());
    }
    final restoredIndex = math.max(
      0,
      math.min(snapshot.activeIndex, restoredDocuments.length - 1),
    );

    setState(() {
      _documents
        ..clear()
        ..addAll(restoredDocuments);
      _activeIndex = restoredIndex;
      _resetDocumentHistories();
      _editor.value = _historyFor(_active!).currentValue!;
      _suggestions = const [];
    });
    _refreshSuggestions(
      _editor.text,
      _editor.selection,
      documentName: _active?.name,
    );
    unawaited(_persistSession());
    _message('Recovery point restored.');
  }

  void _cancelScheduledPersistence() {
    _autosave?.cancel();
    _autosave = null;
    _autosaveMaxWait?.cancel();
    _autosaveMaxWait = null;
  }

  void _schedulePersistence() {
    _autosave?.cancel();
    // Save quickly after a pause, but also checkpoint at least once per
    // second during continuous typing when the debounce keeps resetting.
    _autosave = Timer(
      const Duration(milliseconds: 250),
      _flushScheduledPersistence,
    );
    _autosaveMaxWait ??= Timer(
      const Duration(seconds: 1),
      _flushScheduledPersistence,
    );
  }

  void _flushScheduledPersistence() {
    _cancelScheduledPersistence();
    unawaited(_persistSession());
  }

  void _onTextChanged(String value) {
    if (_documents.isEmpty) {
      return;
    }
    final document = _documents[_activeIndex];
    _historyFor(document).record(_editor.value);
    setState(() {
      _documents[_activeIndex] = document.copyWith(
        content: value,
        selectionBaseOffset: _selectionBase(_editor.value),
        selectionExtentOffset: _selectionExtent(_editor.value),
        isDirty: _isDirtyAfterEdit(document, value),
      );
      _refreshSuggestions(value, _editor.selection, documentName: document.name);
    });
    _schedulePersistence();
  }

  void _refreshSuggestions(
    String value,
    TextSelection selection, {
    String? documentName,
  }) {
    if (!_smartSuggestions || !selection.isValid || !selection.isCollapsed) {
      _suggestions = const [];
      return;
    }
    final cursor = selection.extentOffset;
    final prefix = SmartCompletion.prefixBeforeCursor(value, cursor) ?? '';
    _suggestions = SmartCompletion.complete(
      text: value,
      prefix: prefix,
      cursor: cursor,
      documentName: documentName ?? _active?.name ?? '',
    );
  }

  void _applyProgrammaticEdit(
    TextEditingValue value, {
    bool forceNewGroup = true,
  }) {
    final document = _active;
    if (document == null) {
      return;
    }

    _historyFor(document).record(value, forceNewGroup: forceNewGroup);
    setState(() {
      _documents[_activeIndex] = document.copyWith(
        content: value.text,
        selectionBaseOffset: _selectionBase(value),
        selectionExtentOffset: _selectionExtent(value),
        isDirty: _isDirtyAfterEdit(document, value.text),
      );
      _editor.value = value;
      _refreshSuggestions(value.text, value.selection, documentName: document.name);
    });
    _schedulePersistence();
  }

  void _applyHistoryValue(TextEditingValue value) {
    final document = _active;
    if (document == null) {
      return;
    }

    setState(() {
      _documents[_activeIndex] = document.copyWith(
        content: value.text,
        selectionBaseOffset: _selectionBase(value),
        selectionExtentOffset: _selectionExtent(value),
        isDirty: _isDirtyAfterEdit(document, value.text),
      );
      _editor.value = value;
      _refreshSuggestions(value.text, value.selection, documentName: document.name);
    });
    _schedulePersistence();
  }

  void _undo() {
    final document = _active;
    if (document == null) {
      return;
    }
    final value = _historyFor(document).undo();
    if (value != null) {
      _applyHistoryValue(value);
    }
  }

  void _redo() {
    final document = _active;
    if (document == null) {
      return;
    }
    final value = _historyFor(document).redo();
    if (value != null) {
      _applyHistoryValue(value);
    }
  }

  void _activate(int index) {
    if (index < 0 || index >= _documents.length) {
      return;
    }
    final current = _active;
    if (current != null) {
      _historyFor(current).updateSelection(_editor.selection);
    }
    final next = _documents[index];
    final nextValue = _historyFor(next).currentValue ??
        TextEditingValue(
          text: next.content,
          selection: _selectionForDocument(next),
        );
    setState(() {
      _activeIndex = index;
      _editor.value = nextValue;
      _suggestions = const [];
    });
    _refreshSuggestions(nextValue.text, nextValue.selection, documentName: next.name);
    unawaited(_persistSession());
  }

  void _newDocument() {
    final document = _blankDocument();
    _savedContents[document.id] = '';
    _savedFormats[document.id] = _formatSignature(document);
    final value = _historyFor(document).currentValue!;
    setState(() {
      _documents.add(document);
      _activeIndex = _documents.length - 1;
      _editor.value = value;
      _suggestions = const [];
    });
    _focus.requestFocus();
    unawaited(_persistSession());
  }

  Future<bool> _confirmLargeFile(SafDocumentFile file) async {
    const threshold = 10 * 1024 * 1024;
    if (file.length < threshold) return true;
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Large text file'),
            content: Text(
              '${file.name} is ${(file.length / (1024 * 1024)).toStringAsFixed(1)} MB. '
              'Large documents can use substantial memory while editing. Continue?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Open'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<TextEncoding?> _chooseFallbackEncoding() {
    return showDialog<TextEncoding>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Choose text encoding'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final encoding in TextEncoding.values)
              ListTile(
                title: Text(encoding.label),
                onTap: () => Navigator.pop(dialogContext, encoding),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  Future<DecodedText?> _decodeFile(Uint8List bytes) async {
    try {
      return TextFileCodec.decode(bytes);
    } on FormatException catch (error) {
      if (!error.message.toString().startsWith('This file is not valid UTF-8')) {
        rethrow;
      }
      final fallback = await _chooseFallbackEncoding();
      if (!mounted || fallback == null) return null;
      return TextFileCodec.decode(bytes, fallbackEncoding: fallback);
    }
  }

  Future<void> _openDocuments() async {
    try {
      final saf = Saf();
      final files = await saf.pickFiles(
        mimeTypes: const ['text/*', 'application/json', 'application/xml', '*/*'],
        persistablePermission: true,
      );
      if (!mounted || files.isEmpty) return;

      for (final file in files) {
        try {
          if (!await _confirmLargeFile(file) || !mounted) continue;
          final bytes = await saf.readFileBytes(file.uri);
          if (!mounted) return;
          final decoded = await _decodeFile(bytes);
          if (!mounted || decoded == null) continue;

          final found =
              _documents.indexWhere((doc) => doc.uri == file.uri);
          if (found >= 0) {
            _activate(found);
            continue;
          }

          final document = EditorDocument(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: file.name,
            content: decoded.text,
            uri: file.uri,
            encoding: decoded.encoding.name,
            lineEnding: decoded.lineEnding.name,
            hasBom: decoded.hasBom,
          );
          _savedContents[document.id] = decoded.text;
          _savedFormats[document.id] = _formatSignature(document);
          final value = _historyFor(document).currentValue!;
          setState(() {
            _documents.add(document);
            _activeIndex = _documents.length - 1;
            _editor.value = value;
            _suggestions = const [];
          });
        } catch (error) {
          _message('Could not open ${file.name}: $error');
        }
      }
      _refreshSuggestions(
        _editor.text,
        _editor.selection,
        documentName: _active?.name,
      );
      unawaited(_persistSession());
      _focus.requestFocus();
    } catch (error) {
      _message('Could not open files: $error');
    }
  }

  Uint8List _encodedDocument(EditorDocument document) {
    final encoding =
        TextEncoding.fromName(document.encoding) ?? TextEncoding.utf8;
    final lineEnding = LineEnding.fromName(document.lineEnding);
    return TextFileCodec.encode(
      document.content,
      encoding: encoding,
      lineEnding: lineEnding,
      hasBom: document.hasBom,
    );
  }

  Future<void> _saveDocument() async {
    final document = _active;
    if (document == null) return;
    if (document.uri == null && document.parentUri == null) {
      await _saveAsDocument();
      return;
    }

    try {
      final bytes = _encodedDocument(document);
      final saf = Saf();
      String? updatedUri = document.uri;

      if (document.parentUri != null) {
        final trackedFile = await saf.child(
          document.parentUri!,
          [document.name],
        );
        if (trackedFile == null || trackedFile.uri != document.uri) {
          throw StateError(
            'The original file is missing or has been replaced. Use Save As to choose a new destination.',
          );
        }
        final savedFile = await saf.writeFileBytes(
          document.parentUri!,
          document.name,
          'text/plain',
          bytes,
          overwrite: true,
        );
        updatedUri = savedFile.uri;
      } else {
        await saf.withFileDescriptor(
          document.uri!,
          'wt',
          (descriptor) async {
            await File(descriptor.path).writeAsBytes(bytes, flush: true);
          },
        );
      }

      if (!mounted) return;
      final index = _documents.indexWhere((item) => item.id == document.id);
      if (index < 0) return;
      final current = _documents[index];
      final hasNewerEdits = current.content != document.content ||
          _formatSignature(current) != _formatSignature(document);
      final saved = current.copyWith(
        uri: updatedUri,
        isDirty: hasNewerEdits,
      );
      setState(() {
        _documents[index] = saved;
        _savedContents[saved.id] = document.content;
        _savedFormats[saved.id] = _formatSignature(document);
      });
      unawaited(_persistSession());
      _message(
        hasNewerEdits
            ? 'Saved. Newer edits are still unsaved.'
            : 'Saved ${saved.name}',
      );
    } on FormatException catch (error) {
      _message(error.message.toString());
    } catch (error) {
      _message(
        'Could not save to the original location. Access may have changed; use Save As to choose another location. $error',
      );
    }
  }

  Future<String?> _requestFileName(String suggestedName) {
    var fileName = suggestedName;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('File name'),
        content: TextFormField(
          initialValue: suggestedName,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'document.txt',
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => fileName = value,
          onFieldSubmitted: (value) =>
              Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, fileName.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Future<bool> _confirmOverwrite(String name) async {
    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Replace existing file?'),
            content: Text(
              'A file named "$name" already exists in this location. Replace it?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Replace'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _writeCopy({required bool updateDocument}) async {
    final initial = _active;
    if (initial == null) return;
    final suggestedName =
        initial.name.contains('.') ? initial.name : '${initial.name}.txt';
    final name = await _requestFileName(suggestedName);
    if (!mounted || name == null) return;
    if (name.isEmpty || name.contains('/') || name.contains(r'\')) {
      _message('Enter a valid file name without folder separators.');
      return;
    }

    try {
      final directory = await Saf().pickDirectory(
        writePermission: true,
        persistablePermission: true,
      );
      if (!mounted || directory == null) return;

      final currentIndex =
          _documents.indexWhere((item) => item.id == initial.id);
      if (currentIndex < 0) return;
      final current = _documents[currentIndex];
      final existing = await Saf().child(directory.uri, [name]);
      if (!mounted) return;
      final overwrite = existing != null;
      if (overwrite && !await _confirmOverwrite(name)) return;
      if (!mounted) return;

      final bytes = _encodedDocument(current);
      final savedFile = await Saf().writeFileBytes(
        directory.uri,
        name,
        'text/plain',
        bytes,
        overwrite: overwrite,
      );

      if (!mounted) return;
      if (updateDocument) {
        final index = _documents.indexWhere((item) => item.id == current.id);
        if (index < 0) return;
        final latest = _documents[index];
        final hasNewerEdits = latest.content != current.content ||
            _formatSignature(latest) != _formatSignature(current);
        final saved = latest.copyWith(
          name: savedFile.name,
          uri: savedFile.uri,
          parentUri: directory.uri,
          isDirty: hasNewerEdits,
        );
        setState(() {
          _documents[index] = saved;
          _savedContents[saved.id] = current.content;
          _savedFormats[saved.id] = _formatSignature(current);
        });
        _message(
          hasNewerEdits
              ? 'Saved. Newer edits are still unsaved.'
              : 'Saved ${saved.name}',
        );
      } else {
        _message('Exported ${savedFile.name}');
      }
      unawaited(_persistSession());
    } on FormatException catch (error) {
      _message(error.message.toString());
    } catch (error) {
      _message('Could not write the file: $error');
    }
  }

  Future<void> _saveAsDocument() => _writeCopy(updateDocument: true);

  Future<void> _exportDocument() => _writeCopy(updateDocument: false);

  Future<void> _showFileFormatSettings() async {
    final document = _active;
    if (document == null) return;
    final currentEncoding =
        TextEncoding.fromName(document.encoding) ?? TextEncoding.utf8;
    final encoding = await showDialog<TextEncoding>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Text encoding'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in TextEncoding.values)
              ListTile(
                title: Text(option.label),
                trailing: option == currentEncoding
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(dialogContext, option),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || encoding == null) return;

    final currentLineEnding = LineEnding.fromName(document.lineEnding);
    final lineEnding = await showDialog<LineEnding>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Line endings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in LineEnding.values)
              ListTile(
                title: Text(option.label),
                trailing: option == currentLineEnding
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(dialogContext, option),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (!mounted || lineEnding == null) return;

    final index = _documents.indexWhere((item) => item.id == document.id);
    if (index < 0) return;
    final current = _documents[index];
    final hasBom = encoding == currentEncoding
        ? current.hasBom
        : encoding == TextEncoding.utf16Le ||
            encoding == TextEncoding.utf16Be;
    final updated = current.copyWith(
      encoding: encoding.name,
      lineEnding: lineEnding.name,
      hasBom: hasBom,
    );
    setState(() {
      _documents[index] = updated.copyWith(
        isDirty: _isDirtyAfterEdit(updated, updated.content),
      );
    });
    unawaited(_persistSession());
    _message('Format set to ${encoding.label} · ${lineEnding.label}');
  }

  void _insertSuggestion(SmartCompletionItem suggestion) {
    final value = _editor.value;
    final cursor = value.selection.isValid
        ? value.selection.extentOffset
        : value.text.length;
    final prefix = SmartCompletion.prefixBeforeCursor(value.text, cursor) ?? '';
    final start = cursor - prefix.length;
    final text = value.text.replaceRange(start, cursor, suggestion.insertText);
    _applyProgrammaticEdit(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: start + suggestion.insertText.length,
      ),
    ));
    _focus.requestFocus();
  }

  Future<bool> _confirmClosingDocuments(
    List<EditorDocument> documents,
  ) async {
    final dirtyCount = documents.where((document) => document.isDirty).length;
    if (dirtyCount == 0) return true;

    return await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Unsaved documents'),
            content: Text(
              dirtyCount == 1
                  ? 'One document has unsaved changes. Close it and discard those changes?'
                  : '$dirtyCount documents have unsaved changes. Close them and discard those changes?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Discard and close'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _closeDocuments(Set<String> documentIds) async {
    final closing = _documents
        .where((document) => documentIds.contains(document.id))
        .toList();
    if (closing.isEmpty) return true;
    if (!await _confirmClosingDocuments(closing) || !mounted) return false;

    final currentId = _active?.id;
    final previousIndex = _activeIndex;
    for (final document in closing) {
      _histories.remove(document.id);
      _savedContents.remove(document.id);
      _savedFormats.remove(document.id);
    }

    final remaining = _documents
        .where((document) => !documentIds.contains(document.id))
        .toList();
    if (remaining.isEmpty) {
      final blank = _blankDocument();
      remaining.add(blank);
      _savedContents[blank.id] = '';
      _savedFormats[blank.id] = _formatSignature(blank);
    }

    final stillActive = currentId == null
        ? -1
        : remaining.indexWhere((document) => document.id == currentId);
    final nextIndex = stillActive >= 0
        ? stillActive
        : math.min(previousIndex, remaining.length - 1);

    setState(() {
      _documents
        ..clear()
        ..addAll(remaining);
      _activeIndex = math.max(0, nextIndex);
      _editor.value = _historyFor(_active!).currentValue!;
      _suggestions = const [];
    });
    _refreshSuggestions(
      _editor.text,
      _editor.selection,
      documentName: _active?.name,
    );
    unawaited(_persistSession());
    return true;
  }

  Future<void> _closeDocument(int index) async {
    if (index < 0 || index >= _documents.length) return;
    await _closeDocuments({_documents[index].id});
  }

  Future<void> _closeOtherDocuments(int index) async {
    if (index < 0 || index >= _documents.length) return;
    final keepId = _documents[index].id;
    final ids = _documents
        .where((document) => document.id != keepId)
        .map((document) => document.id)
        .toSet();
    final closed = await _closeDocuments(ids);
    if (!mounted || !closed) return;
    final keepIndex =
        _documents.indexWhere((document) => document.id == keepId);
    if (keepIndex >= 0) _activate(keepIndex);
  }

  Future<void> _closeAllDocuments() async {
    await _closeDocuments(_documents.map((document) => document.id).toSet());
  }

  String _newDocumentId() {
    var id = DateTime.now().microsecondsSinceEpoch.toString();
    var suffix = 1;
    while (_documents.any((document) => document.id == id)) {
      id = '${DateTime.now().microsecondsSinceEpoch}-$suffix';
      suffix++;
    }
    return id;
  }

  Future<String?> _requestDocumentName(String initialName) {
    var name = initialName;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Rename document'),
        content: TextFormField(
          initialValue: initialName,
          autofocus: true,
          onChanged: (value) => name = value,
          onFieldSubmitted: (value) =>
              Navigator.pop(dialogContext, value.trim()),
          decoration: const InputDecoration(
            labelText: 'Document name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, name.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  Future<void> _renameDocument(int index) async {
    if (index < 0 || index >= _documents.length) return;
    final document = _documents[index];
    final name = await _requestDocumentName(document.name);
    if (!mounted || name == null || name == document.name) return;
    if (name.isEmpty || name.contains('/') || name.contains(String.fromCharCode(92))) {
      _message('Enter a valid document name without folder separators.');
      return;
    }

    try {
      var updatedUri = document.uri;
      if (document.uri != null) {
        final renamed = await Saf().rename(document.uri!, name);
        updatedUri = renamed.uri;
      }
      if (!mounted) return;
      final currentIndex =
          _documents.indexWhere((item) => item.id == document.id);
      if (currentIndex < 0) return;
      setState(() {
        _documents[currentIndex] =
            _documents[currentIndex].copyWith(name: name, uri: updatedUri);
      });
      unawaited(_persistSession());
      _message('Renamed to $name');
    } catch (error) {
      _message('Could not rename this document: $error');
    }
  }

  void _duplicateDocument(int index) {
    if (index < 0 || index >= _documents.length) return;
    final original = _documents[index];
    var name = '${original.name} copy';
    var suffix = 2;
    while (_documents.any((document) => document.name == name)) {
      name = '${original.name} copy $suffix';
      suffix++;
    }

    final duplicate = EditorDocument(
      id: _newDocumentId(),
      name: name,
      content: original.content,
      encoding: original.encoding,
      lineEnding: original.lineEnding,
      hasBom: original.hasBom,
      selectionBaseOffset: original.selectionBaseOffset,
      selectionExtentOffset: original.selectionExtentOffset,
      isDirty: true,
    );
    final value = TextEditingValue(
      text: duplicate.content,
      selection: _selectionForDocument(duplicate),
    );
    setState(() {
      _documents.add(duplicate);
      _activeIndex = _documents.length - 1;
      _historyFor(duplicate).reset(value);
      _editor.value = value;
      _suggestions = const [];
    });
    _refreshSuggestions(
      value.text,
      value.selection,
      documentName: duplicate.name,
    );
    _focus.requestFocus();
    unawaited(_persistSession());
  }

  void _handleDocumentMenu(int index, String action) {
    switch (action) {
      case 'rename':
        unawaited(_renameDocument(index));
        break;
      case 'duplicate':
        _duplicateDocument(index);
        break;
      case 'close':
        unawaited(_closeDocument(index));
        break;
      case 'closeOthers':
        unawaited(_closeOtherDocuments(index));
        break;
      case 'closeAll':
        unawaited(_closeAllDocuments());
        break;
    }
  }

  void _findMatch(String query, {bool backwards = false}) {
    if (query.isEmpty) {
      return;
    }
    final text = _editor.text;
    final selection = _editor.selection;
    final offset = backwards
        ? (selection.isValid ? selection.start : text.length)
        : (selection.isValid ? selection.end : 0);
    final index = backwards
        ? TextSearch.findPrevious(
            text,
            query,
            beforeOffset: offset,
          )
        : TextSearch.findNext(
            text,
            query,
            fromOffset: offset,
          );
    if (index == null) {
      _message('No matches found');
      return;
    }
    _editor.selection = TextSelection(
      baseOffset: index,
      extentOffset: index + query.length,
    );
  }

  void _replaceOne(String query, String replacement) {
    if (query.isEmpty) {
      return;
    }

    final value = _editor.value;
    final selection = value.selection;
    int? matchStart;
    if (selection.isValid &&
        !selection.isCollapsed &&
        selection.end - selection.start == query.length &&
        value.text
                .substring(selection.start, selection.end)
                .toLowerCase() ==
            query.toLowerCase()) {
      matchStart = selection.start;
    } else {
      matchStart = TextSearch.findNext(
        value.text,
        query,
        fromOffset: selection.isValid ? selection.end : 0,
      );
    }

    if (matchStart == null) {
      _message('No matches found');
      return;
    }

    final end = matchStart + query.length;
    final text = value.text.replaceRange(matchStart, end, replacement);
    _applyProgrammaticEdit(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: matchStart + replacement.length),
    ));
  }

  int _replaceAll(String query, String replacement) {
    final result = TextSearch.replaceAll(_editor.text, query, replacement);
    if (result.replacements == 0) {
      _message('No matches found');
      return 0;
    }

    _applyProgrammaticEdit(TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.text.length),
    ));
    _message('Replaced ${result.replacements} occurrences');
    return result.replacements;
  }

  Future<void> _showFindReplace() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _FindReplaceDialog(
        countMatches: (query) =>
            TextSearch.findAll(_editor.text, query).length,
        onFindPrevious: (query) => _findMatch(query, backwards: true),
        onFindNext: _findMatch,
        onReplaceOne: _replaceOne,
        onReplaceAll: _replaceAll,
      ),
    );
    if (mounted) {
      _focus.requestFocus();
    }
  }

  void _message(String text) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  void _selectAll() {
    _editor.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _editor.text.length,
    );
    _focus.requestFocus();
  }

  Future<void> _copySelection() async {
    final value = _editor.value;
    final selection = value.selection;
    if (!selection.isValid || selection.isCollapsed) {
      _message('Select text to copy');
      return;
    }
    await Clipboard.setData(ClipboardData(
      text: value.text.substring(selection.start, selection.end),
    ));
    if (mounted) {
      _message('Copied');
    }
  }

  Future<void> _cutSelection() async {
    final value = _editor.value;
    final selection = value.selection;
    if (!selection.isValid || selection.isCollapsed) {
      _message('Select text to cut');
      return;
    }
    final selectedText = value.text.substring(selection.start, selection.end);
    await Clipboard.setData(ClipboardData(text: selectedText));
    if (!mounted || _editor.value != value) {
      return;
    }
    final text = value.text.replaceRange(selection.start, selection.end, '');
    _applyProgrammaticEdit(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: selection.start),
    ));
    _focus.requestFocus();
  }

  Future<void> _paste() async {
    final clipboard = await Clipboard.getData('text/plain');
    if (!mounted || clipboard?.text == null) {
      return;
    }
    final value = _editor.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    final pastedText = clipboard!.text!;
    final text = value.text.replaceRange(
      selection.start,
      selection.end,
      pastedText,
    );
    _applyProgrammaticEdit(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: selection.start + pastedText.length,
      ),
    ));
    _focus.requestFocus();
  }

  Future<void> _showAppearanceStudio() async {
    final store = _appearanceSelectionStore;
    if (store == null) { _message('Appearance settings are not available yet.'); return; }
    final original = widget.appearance;
    final selected = await showDialog<AppearanceSelection>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AppearanceStudio(
        catalog: widget.catalog,
        initialSelection: original,
        onPreview: widget.onAppearanceChanged,
        onTypography: _showTypographyStudio,
      ),
    );
    if (!mounted) return;
    if (selected == null) { widget.onAppearanceChanged(original); return; }
    try {
      await store.save(selected);
      if (!mounted) return;
      widget.onAppearanceChanged(selected);
      _message('Appearance changes applied.');
    } catch (error) {
      widget.onAppearanceChanged(original);
      _message('Could not save appearance settings: $error');
    }
  }

  Future<void> _showTypographyStudio() async {
    final store = _appearanceStore;
    if (store == null) {
      _message('Typography settings are not available yet.');
      return;
    }

    final original = _typographySettings;
    var draft = original;
    final importedDuringPreview = <CustomFontRecord>[];

    void preview(TypographySettings next, StateSetter refreshDialog) {
      draft = next;
      if (mounted) setState(() => _typographySettings = draft);
      refreshDialog(() {});
    }

    Future<void> importFont(StateSetter refreshDialog) async {
      try {
        final files = await Saf().pickFiles(
          mimeTypes: const ['font/ttf', 'font/otf', 'application/x-font-ttf', '*/*'],
          persistablePermission: false,
        );
        if (!mounted || files.isEmpty) return;
        final file = files.first;
        final extension = file.name.toLowerCase();
        if (!extension.endsWith('.ttf') && !extension.endsWith('.otf')) {
          throw const FormatException('Choose a .ttf or .otf font file.');
        }
        if (file.length > AppearanceStore.maxFontBytes) {
          throw StateError('Choose a font file smaller than 20 MiB.');
        }

        final bytes = await Saf().readFileBytes(file.uri);
        if (!mounted) return;
        final imported = await store.importFont(
          sourceName: file.name,
          bytes: bytes,
          existingFonts: draft.customFonts,
        );
        try {
          await store.registerFont(imported);
        } catch (_) {
          await store.deleteFont(imported);
          rethrow;
        }
        importedDuringPreview.add(imported);
        preview(
          draft.copyWith(
            customFonts: [...draft.customFonts, imported],
            editorFontFamily: imported.family,
          ),
          refreshDialog,
        );
        _message('Imported ${imported.name}. Choose it for the interface or editor.');
      } catch (error) {
        _message('Could not import that font: $error');
      }
    }

    final applied = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) {
          final fonts = draft.customFonts;
          final interfaceValid = draft.interfaceFontFamily.isEmpty ||
              fonts.any((font) => font.family == draft.interfaceFontFamily);
          final editorValid = draft.editorFontFamily == 'monospace' ||
              fonts.any((font) => font.family == draft.editorFontFamily);

          return AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('Typography Studio')),
                IconButton(
                  tooltip: 'Import TTF / OTF font',
                  onPressed: () => importFont(refreshDialog),
                  icon: const Icon(Icons.file_upload_outlined),
                ),
              ],
            ),
            content: SizedBox(
              width: 440,
              height: 560,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'INTERFACE FONT',
                      style: Theme.of(dialogContext).textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.2,
                            color: Colors.white54,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: interfaceValid ? draft.interfaceFontFamily : '',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('System default'),
                        ),
                        for (final font in fonts)
                          DropdownMenuItem(
                            value: font.family,
                            child: Text(font.name),
                          ),
                      ],
                      onChanged: (value) => preview(
                        draft.copyWith(interfaceFontFamily: value ?? ''),
                        refreshDialog,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'EDITOR FONT',
                      style: Theme.of(dialogContext).textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.2,
                            color: Colors.white54,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: editorValid ? draft.editorFontFamily : 'monospace',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'monospace',
                          child: Text('Monospace'),
                        ),
                        for (final font in fonts)
                          DropdownMenuItem(
                            value: font.family,
                            child: Text(font.name),
                          ),
                      ],
                      onChanged: (value) => preview(
                        draft.copyWith(editorFontFamily: value ?? 'monospace'),
                        refreshDialog,
                      ),
                    ),
                    if (fonts.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        'IMPORTED FONTS',
                        style: Theme.of(dialogContext).textTheme.labelSmall?.copyWith(
                              letterSpacing: 1.2,
                              color: Colors.white54,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      for (final font in fonts)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.font_download_outlined),
                          title: Text(font.name),
                          subtitle: const Text('Stored privately on this device'),
                          trailing: IconButton(
                            tooltip: 'Remove from this profile',
                            onPressed: () {
                              final remaining = fonts
                                  .where((item) => item.id != font.id)
                                  .toList(growable: false);
                              preview(
                                draft.copyWith(
                                  customFonts: remaining,
                                  interfaceFontFamily:
                                      draft.interfaceFontFamily == font.family
                                          ? ''
                                          : draft.interfaceFontFamily,
                                  editorFontFamily:
                                      draft.editorFontFamily == font.family
                                          ? 'monospace'
                                          : draft.editorFontFamily,
                                ),
                                refreshDialog,
                              );
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                    ],
                    const Divider(height: 24),
                    Row(
                      children: [
                        const Expanded(child: Text('Editor size')),
                        Text('${draft.editorFontSize.round()} sp'),
                      ],
                    ),
                    Slider(
                      value: draft.editorFontSize,
                      min: 12,
                      max: 32,
                      divisions: 20,
                      onChanged: (value) => preview(
                        draft.copyWith(editorFontSize: value),
                        refreshDialog,
                      ),
                    ),
                    Row(
                      children: [
                        const Expanded(child: Text('Line spacing')),
                        Text('${draft.lineHeight.toStringAsFixed(2)}×'),
                      ],
                    ),
                    Slider(
                      value: draft.lineHeight,
                      min: 1.1,
                      max: 2.2,
                      divisions: 22,
                      onChanged: (value) => preview(
                        draft.copyWith(lineHeight: value),
                        refreshDialog,
                      ),
                    ),
                    Row(
                      children: [
                        const Expanded(child: Text('Letter spacing')),
                        Text(draft.letterSpacing.toStringAsFixed(2)),
                      ],
                    ),
                    Slider(
                      value: draft.letterSpacing,
                      min: -0.5,
                      max: 1.5,
                      divisions: 20,
                      onChanged: (value) => preview(
                        draft.copyWith(letterSpacing: value),
                        refreshDialog,
                      ),
                    ),
                    Row(
                      children: [
                        const Expanded(child: Text('Editor side margins')),
                        Text('${draft.horizontalMargin.round()} px'),
                      ],
                    ),
                    Slider(
                      value: draft.horizontalMargin,
                      min: 8,
                      max: 40,
                      divisions: 16,
                      onChanged: (value) => preview(
                        draft.copyWith(horizontalMargin: value),
                        refreshDialog,
                      ),
                    ),
                    Row(
                      children: [
                        const Expanded(child: Text('Editor top margin')),
                        Text('${draft.verticalMargin.round()} px'),
                      ],
                    ),
                    Slider(
                      value: draft.verticalMargin,
                      min: 0,
                      max: 32,
                      divisions: 16,
                      onChanged: (value) => preview(
                        draft.copyWith(verticalMargin: value),
                        refreshDialog,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111117),
                        border: Border.all(color: const Color(0xFF393744)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'The quick brown fox jumps over the lazy dog.\n'
                        'Waffleish · 0123456789 · Aa Bb Cc',
                        style: TextStyle(
                          fontFamily: draft.editorFontFamily,
                          fontSize: draft.editorFontSize,
                          height: draft.lineHeight,
                          letterSpacing: draft.letterSpacing,
                          color: const Color(0xFFE8E5EF),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Changes preview live in the editor. Cancel restores the previous settings; Apply saves them for the next launch.',
                      style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                            color: Colors.white54,
                          ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );

    if (!mounted) return;
    if (applied == true) {
      try {
        await store.save(draft);
        final retainedIds = draft.customFonts.map((font) => font.id).toSet();
        for (final font in original.customFonts) {
          if (!retainedIds.contains(font.id)) await store.deleteFont(font);
        }
        for (final font in importedDuringPreview) {
          if (!retainedIds.contains(font.id)) await store.deleteFont(font);
        }
        setState(() => _typographySettings = draft);
        _message('Typography settings applied.');
      } catch (error) {
        setState(() => _typographySettings = original);
        for (final font in importedDuringPreview) {
          await store.deleteFont(font);
        }
        _message('Could not save typography settings: $error');
      }
    } else {
      setState(() => _typographySettings = original);
      for (final font in importedDuringPreview) {
        await store.deleteFont(font);
      }
    }
  }

  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppearanceScope.of(context).color('--bg-dialog'),
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Minimal settings', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Smart suggestions'),
                  value: _smartSuggestions,
                  onChanged: (value) {
                    setState(() {
                      _smartSuggestions = value;
                      _refreshSuggestions(
                        _editor.text,
                        _editor.selection,
                        documentName: _active?.name,
                      );
                    });
                    refresh(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-close markup tags'),
                  subtitle: const Text('Insert a matching closing tag in HTML, XML, SVG and JSX files.'),
                  value: _autoCloseMarkupTags,
                  onChanged: (value) {
                    setState(() => _autoCloseMarkupTags = value);
                    refresh(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Pair brackets and quotes'),
                  value: _pairDelimiters,
                  onChanged: (value) {
                    setState(() => _pairDelimiters = value);
                    refresh(() {});
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    Future<void>.delayed(Duration.zero, _showTypographyStudio);
                  },
                  icon: const Icon(Icons.text_fields),
                  label: const Text('Typography & fonts…'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final text = _editor.text;
    final lines = text.isEmpty ? 1 : '\n'.allMatches(text).length + 1;
    final words = text.trim().isEmpty ? 0 : RegExp(r'\s+').allMatches(text.trim()).length + 1;
    final document = _active!;

    final baseTheme = Theme.of(context);
    final interfaceFamily = _typographySettings.interfaceFontFamily;
    final appTheme = interfaceFamily.isEmpty
        ? baseTheme
        : baseTheme.copyWith(
            textTheme: baseTheme.textTheme.apply(fontFamily: interfaceFamily),
          );

    return Theme(
      data: appTheme,
      child: Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'waffleish',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 19,
              letterSpacing: -0.6,
              fontFamily: AppearanceScope.of(context).isMonospaced ? 'monospace' : null,
            ),
          ),
          AnimatedSwitcher(
            duration: AppearanceScope.of(context).style.layout.reducedMotion ? Duration.zero : const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: Text(
              document.name,
              key: ValueKey(document.id),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Colors.white54,
                    letterSpacing: 0.15,
                  ),
            ),
          ),
        ]),
        actions: [
          if (AppearanceScope.of(context).style.layout.showToolbar) ...[
          IconButton(tooltip: 'New document', onPressed: _newDocument, icon: const Icon(Icons.add)),
          IconButton(tooltip: 'Open file', onPressed: _openDocuments, icon: const Icon(Icons.folder_open_outlined)),
          IconButton(
            tooltip: document.uri == null && document.parentUri == null
                ? 'Save as'
                : 'Save',
            onPressed: _saveDocument,
            icon: const Icon(Icons.save_outlined),
          ),
          IconButton(
            tooltip: 'Appearance Studio',
            onPressed: _showAppearanceStudio,
            icon: const Icon(Icons.palette_outlined),
          ),
          ],
          PopupMenuButton<String>(
            key: const ValueKey('editor-actions-menu'),
            tooltip: 'Editor actions',
            onSelected: (value) {
              switch (value) {
                case 'newDocument':
                  _newDocument();
                  break;
                case 'openFile':
                  unawaited(_openDocuments());
                  break;
                case 'save':
                  unawaited(_saveDocument());
                  break;
                case 'undo':
                  _undo();
                  break;
                case 'redo':
                  _redo();
                  break;
                case 'selectAll':
                  _selectAll();
                  break;
                case 'cut':
                  unawaited(_cutSelection());
                  break;
                case 'copy':
                  unawaited(_copySelection());
                  break;
                case 'paste':
                  unawaited(_paste());
                  break;
                case 'findReplace':
                  unawaited(_showFindReplace());
                  break;
                case 'saveAs':
                  unawaited(_saveAsDocument());
                  break;
                case 'export':
                  unawaited(_exportDocument());
                  break;
                case 'fileFormat':
                  unawaited(_showFileFormatSettings());
                  break;
                case 'recoveryHistory':
                  unawaited(_showRecoveryHistory());
                  break;
                case 'renameActive':
                  unawaited(_renameDocument(_activeIndex));
                  break;
                case 'duplicateActive':
                  _duplicateDocument(_activeIndex);
                  break;
                case 'closeAll':
                  unawaited(_closeAllDocuments());
                  break;
                case 'settings':
                  _showSettings();
                  break;
                case 'appearance':
                  _showAppearanceStudio();
                  break;
                case 'close':
                  _closeDocument(_activeIndex);
                  break;
              }
            },
            itemBuilder: (context) {
              final history = _historyFor(document);
              return [
                const PopupMenuItem(
                  value: 'newDocument',
                  child: ListTile(leading: Icon(Icons.add), title: Text('New document'), contentPadding: EdgeInsets.zero),
                ),
                const PopupMenuItem(
                  value: 'openFile',
                  child: ListTile(leading: Icon(Icons.folder_open_outlined), title: Text('Open file'), contentPadding: EdgeInsets.zero),
                ),
                const PopupMenuItem(
                  value: 'save',
                  child: ListTile(leading: Icon(Icons.save_outlined), title: Text('Save'), contentPadding: EdgeInsets.zero),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: 'undo',
                  enabled: history.canUndo,
                  child: const ListTile(
                    leading: Icon(Icons.undo),
                    title: Text('Undo'),
                    trailing: Text('Ctrl+Z'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'redo',
                  enabled: history.canRedo,
                  child: const ListTile(
                    leading: Icon(Icons.redo),
                    title: Text('Redo'),
                    trailing: Text('Ctrl+Y'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'selectAll',
                  child: ListTile(
                    leading: Icon(Icons.select_all),
                    title: Text('Select all'),
                    trailing: Text('Ctrl+A'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'cut',
                  child: ListTile(
                    leading: Icon(Icons.content_cut),
                    title: Text('Cut'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'copy',
                  child: ListTile(
                    leading: Icon(Icons.copy),
                    title: Text('Copy'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'paste',
                  child: ListTile(
                    leading: Icon(Icons.content_paste),
                    title: Text('Paste'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(
                  value: 'findReplace',
                  child: ListTile(
                    leading: Icon(Icons.find_replace),
                    title: Text('Find & Replace'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'saveAs',
                  child: ListTile(
                    leading: Icon(Icons.save_as_outlined),
                    title: Text('Save as…'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'export',
                  child: ListTile(
                    leading: Icon(Icons.ios_share_outlined),
                    title: Text('Export copy…'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'fileFormat',
                  child: ListTile(
                    leading: Icon(Icons.text_fields),
                    title: Text('Text format…'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'renameActive',
                  child: ListTile(
                    leading: Icon(Icons.drive_file_rename_outline),
                    title: Text('Rename document'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'duplicateActive',
                  child: ListTile(
                    leading: Icon(Icons.copy_all_outlined),
                    title: Text('Duplicate document'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'closeAll',
                  child: ListTile(
                    leading: Icon(Icons.clear_all),
                    title: Text('Close all documents'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'recoveryHistory',
                  child: ListTile(
                    leading: Icon(Icons.history),
                    title: Text('Recovery history'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'appearance',
                  child: ListTile(
                    leading: Icon(Icons.palette_outlined),
                    title: Text('Appearance Studio'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'settings',
                  child: ListTile(
                    leading: Icon(Icons.tune),
                    title: Text('Minimal settings'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                const PopupMenuItem(
                  value: 'close',
                  child: ListTile(
                    leading: Icon(Icons.close),
                    title: Text('Close document'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ];
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _buildWorkspace(lines, words, text.length, document),
      ),
    );
  }

  Widget _buildWorkspace(int lineCount, int wordCount, int characters, EditorDocument document) {
    final a = AppearanceScope.of(context);
    final layout = a.style.layout;
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 680;
      final rail = wide && (layout.tabPlacement == 'left' || layout.tabMode == 'vertical' || layout.pinnedRail || layout.showSidebar);
      final dual = wide && constraints.maxWidth >= 1080 && layout.dualView && _documents.length > 1;
      final showTabs = !layout.singleDocMode && (_documents.length > 1 || (rail && layout.showSidebar));
      Widget editor = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
          const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): _redo,
          const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
          const SingleActivator(LogicalKeyboardKey.keyA, control: true): _selectAll,
          const SingleActivator(LogicalKeyboardKey.keyX, control: true): () => unawaited(_cutSelection()),
          const SingleActivator(LogicalKeyboardKey.keyC, control: true): () => unawaited(_copySelection()),
          const SingleActivator(LogicalKeyboardKey.keyV, control: true): () => unawaited(_paste()),
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () => unawaited(_showFindReplace()),
          const SingleActivator(LogicalKeyboardKey.keyH, control: true): () => unawaited(_showFindReplace()),
        },
        child: TextField(
          key: const ValueKey('editor-text-field'),
          controller: _editor,
          focusNode: _focus,
          expands: true,
          minLines: null,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textAlignVertical: TextAlignVertical.top,
          inputFormatters: [
            PairingTextInputFormatter(enabled: _pairDelimiters),
            MarkupTagAutoCloseFormatter(documentName: document.name, enabled: _autoCloseMarkupTags),
          ],
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
          onChanged: _onTextChanged,
          style: TextStyle(
            fontFamily: _typographySettings.editorFontFamily,
            fontSize: _typographySettings.editorFontSize,
            height: _typographySettings.lineHeight,
            letterSpacing: _typographySettings.letterSpacing,
            color: a.color('--text-editor', fallback: const Color(0xFFE8E5EF)),
          ),
          decoration: InputDecoration(
            hintText: 'Start writing…',
            hintStyle: TextStyle(color: a.color('--text-placeholder', fallback: Colors.white.withValues(alpha: .25))),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: EdgeInsets.only(top: _typographySettings.verticalMargin, bottom: 24),
          ),
        ),
      );
      if (layout.centeredEditor && wide) {
        editor = Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: a.editorMaxWidth > 0 ? a.editorMaxWidth : 820),
            child: SizedBox.expand(child: editor),
          ),
        );
      }
      final editorSurface = Padding(
        padding: EdgeInsets.fromLTRB(_typographySettings.horizontalMargin, 8, _typographySettings.horizontalMargin, 8),
        child: AppearanceSurface(
          backgroundKey: '--bg-editor',
          radius: layout.hasFlag('paper-sheet') ? 4 : 0,
          border: layout.hasFlag('paper-sheet') || layout.hasFlag('floating-panels') || layout.hasFlag('outlined-controls') || layout.hasFlag('subtle-borders'),
          elevated: layout.hasFlag('paper-sheet') || layout.hasFlag('floating-panels') || layout.hasFlag('cut-paper') || layout.hasFlag('claymorphism'),
          padding: EdgeInsets.symmetric(horizontal: a.editorPadding, vertical: 4),
          child: editor,
        ),
      );
      return Column(children: [
        if (_suggestions.isNotEmpty) _suggestionStrip(),
        Expanded(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (showTabs && rail) _documentStrip(vertical: true),
          Expanded(child: Column(children: [
            if (showTabs && !rail) _documentStrip(),
            Expanded(child: editorSurface),
          ])),
          if (dual) _referencePane(),
        ])),
        if (layout.showStatusBar) _statusBar(lineCount, wordCount, characters, document),
      ]);
    });
  }

  Widget _referencePane() {
    final a = AppearanceScope.of(context);
    final index = _documents.indexWhere((doc) => doc.id != _active?.id);
    if (index < 0) return const SizedBox.shrink();
    final reference = _documents[index];
    return SizedBox(
      width: a.metric('--sidebar-width', 280, min: 220, max: 360),
      child: AppearanceSurface(
        backgroundKey: '--bg-sidebar',
        border: true,
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('REFERENCE · ${reference.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
          const Divider(height: 18),
          Expanded(child: SingleChildScrollView(child: SelectableText(
            reference.content,
            style: TextStyle(fontFamily: a.isMonospaced ? 'monospace' : null, color: a.color('--text-primary'), fontSize: a.uiFontSize),
          ))),
        ]),
      ),
    );
  }

  Widget _documentStrip({bool vertical = false}) {
    final a = AppearanceScope.of(context);
    final layout = a.style.layout;
    final height = a.tabHeight + 12;
    final radius = layout.hasFlag('pill-tabs') ? 999.0 : a.tabRadius;

    Widget buildTab(int index) {
      final doc = _documents[index];
      final selected = index == _activeIndex;
      final active = a.color('--bg-tab-active');
      final inactive = a.color('--bg-tab-inactive');
      final border = a.color('--border-color');
      final accent = a.color('--color-accent');
      final foreground = a.color(selected ? '--text-tab-active' : '--text-tab-inactive');
      final tab = Container(
        constraints: BoxConstraints(minHeight: height - 8, minWidth: vertical ? 0 : 120),
        width: vertical ? null : 188,
        padding: EdgeInsets.symmetric(
          horizontal: a.metric('--tab-padding-h', 12, min: 6, max: 24),
          vertical: a.metric('--tab-padding-v', 5, min: 2, max: 10),
        ),
        decoration: BoxDecoration(
          color: selected ? active : inactive,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: selected ? accent : border, width: a.borderWidth),
          boxShadow: layout.hasFlag('floating-tabs') && selected
              ? [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 8, offset: const Offset(0, 2))]
              : null,
        ),
        child: Row(children: [
          if (doc.isDirty) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.circle, size: 7, color: accent)),
          Expanded(child: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: a.metric('--font-size-tabs', 12, min: 10, max: 18),
              color: foreground, fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              fontFamily: a.isMonospaced ? 'monospace' : null,
            ))),
          PopupMenuButton<String>(
            tooltip: 'Document actions', padding: EdgeInsets.zero, iconSize: 16,
            icon: Icon(Icons.more_vert, color: foreground.withValues(alpha: .7)),
            onSelected: (value) => _handleDocumentMenu(index, value),
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.drive_file_rename_outline), title: Text('Rename'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'duplicate', child: ListTile(leading: Icon(Icons.copy_all_outlined), title: Text('Duplicate'), contentPadding: EdgeInsets.zero)),
              PopupMenuDivider(),
              PopupMenuItem(value: 'close', child: ListTile(leading: Icon(Icons.close), title: Text('Close'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'closeOthers', child: ListTile(leading: Icon(Icons.tab_unselected), title: Text('Close other documents'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'closeAll', child: ListTile(leading: Icon(Icons.clear_all), title: Text('Close all documents'), contentPadding: EdgeInsets.zero)),
            ],
          ),
          IconButton(
            tooltip: 'Close document', visualDensity: VisualDensity.compact, padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: () => _closeDocument(index),
            icon: Icon(Icons.close, size: 14, color: foreground.withValues(alpha: .72)),
          ),
        ]),
      );
      return Padding(
        padding: EdgeInsets.only(bottom: vertical ? a.tabGap : 0, right: vertical ? 0 : a.tabGap),
        child: Material(color: Colors.transparent, child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () => _activate(index),
          child: tab,
        )),
      );
    }

    if (vertical) {
      return SizedBox(
        width: a.metric('--sidebar-width', 184, min: 150, max: 240),
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(8, 8, 6, 8),
          scrollDirection: Axis.vertical,
          itemCount: _documents.length,
          separatorBuilder: (_, _) => SizedBox(height: a.tabGap),
          itemBuilder: (context, index) => buildTab(index),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        scrollDirection: Axis.horizontal,
        itemCount: _documents.length,
        itemBuilder: (context, index) => buildTab(index),
      ),
    );
  }

  Widget _suggestionStrip() => SizedBox(
        height: 42,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          scrollDirection: Axis.horizontal,
          itemCount: _suggestions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) => ActionChip(
            label: Text(
              _suggestions[index].label,
              style: const TextStyle(fontSize: 12),
            ),
            visualDensity: VisualDensity.compact,
            onPressed: () => _insertSuggestion(_suggestions[index]),
          ),
        ),
      );

  Widget _statusBar(int lineCount, int wordCount, int characters, EditorDocument document) {
    final a = AppearanceScope.of(context);
    return Container(
      height: a.metric('--statusbar-height', 34, min: 28, max: 44),
      padding: EdgeInsets.symmetric(horizontal: a.metric('--statusbar-padding', 16, min: 8, max: 28)),
      decoration: BoxDecoration(
        color: a.color('--bg-statusbar'),
        border: Border(top: BorderSide(color: a.color('--border-subtle'))),
      ),
      child: Row(children: [
        Text(document.isDirty ? 'Modified' : 'Saved',
          style: TextStyle(
            fontSize: a.metric('--font-size-status', 11, min: 9, max: 16),
            color: document.isDirty ? a.color('--color-accent') : a.color('--text-muted'),
          )),
        const Spacer(),
        Text('$lineCount lines  ·  $wordCount words  ·  $characters chars',
          style: TextStyle(
            fontSize: a.metric('--font-size-status', 11, min: 9, max: 16) - 1,
            color: a.color('--text-status'),
          )),
      ]),
    );
  }
}


class _RecoveryHistoryDialog extends StatefulWidget {
  const _RecoveryHistoryDialog({
    required this.store,
    required this.currentSnapshot,
    required this.onRestore,
  });

  final RecoveryStore store;
  final SessionSnapshot currentSnapshot;
  final Future<void> Function(SessionSnapshot snapshot) onRestore;

  @override
  State<_RecoveryHistoryDialog> createState() => _RecoveryHistoryDialogState();
}

class _RecoveryHistoryDialogState extends State<_RecoveryHistoryDialog> {
  List<RecoveryEntry> _entries = const [];
  String? _selectedId;
  bool _loading = true;
  bool _working = false;

  RecoveryEntry? get _selected {
    for (final entry in _entries) {
      if (entry.id == _selectedId) return entry;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    setState(() => _loading = true);
    try {
      final entries = await widget.store.list();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        if (!_entries.any((entry) => entry.id == _selectedId)) {
          _selectedId = _entries.isEmpty ? null : _entries.first.id;
        }
        _loading = false;
        _working = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('Could not load recovery history: $error')),
      );
    }
  }

  String _formatTimestamp(DateTime value) {
    final local = value.toLocal();
    String two(int number) => number.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }

  String _entrySummary(RecoveryEntry entry) {
    final documents = entry.snapshot.documents;
    final dirtyCount = documents.where((document) => document.isDirty).length;
    final activeIndex = documents.isEmpty
        ? -1
        : entry.snapshot.activeIndex
            .clamp(0, documents.length - 1)
            .toInt();
    final activeName =
        activeIndex < 0 ? 'Empty session' : documents[activeIndex].name;
    final dirtyText = dirtyCount == 0
        ? 'all saved'
        : '$dirtyCount modified';
    return '${documents.length} document(s) · $dirtyText · active: $activeName';
  }

  Future<void> _createCheckpoint() async {
    setState(() => _working = true);
    try {
      final entry = await widget.store.checkpoint(
        widget.currentSnapshot,
        force: true,
      );
      await _loadEntries();
      if (mounted) {
        setState(() {
          _selectedId = entry?.id ?? _selectedId;
          _working = false;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      _showMessage('Could not create a recovery point: $error');
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _compareSelected() async {
    final entry = _selected;
    if (entry == null) return;
    final currentDocuments = widget.currentSnapshot.documents;
    final currentIndex = currentDocuments.isEmpty
        ? -1
        : widget.currentSnapshot.activeIndex
            .clamp(0, currentDocuments.length - 1);
    if (currentIndex < 0) {
      _showMessage('The current session has no active document to compare.');
      return;
    }

    final current = currentDocuments[currentIndex];
    EditorDocument? recovered;
    for (final document in entry.snapshot.documents) {
      if (document.id == current.id) {
        recovered = document;
        break;
      }
    }
    recovered ??= _matchingRecoveredDocument(entry, current);
    if (recovered == null) {
      _showMessage('This recovery point does not contain the current document.');
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (context) => _RecoveryCompareDialog(
        name: current.name,
        currentText: current.content,
        recoveredText: recovered!.content,
        recoveredAt: entry.createdAt,
      ),
    );
  }

  EditorDocument? _matchingRecoveredDocument(
    RecoveryEntry entry,
    EditorDocument current,
  ) {
    for (final document in entry.snapshot.documents) {
      if (current.uri != null && document.uri == current.uri) return document;
    }
    for (final document in entry.snapshot.documents) {
      if (document.name == current.name) return document;
    }
    return null;
  }

  Future<void> _restoreSelected() async {
    final entry = _selected;
    if (entry == null) return;
    setState(() => _working = true);
    try {
      await widget.onRestore(entry.snapshot);
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      _showMessage('Could not restore this recovery point: $error');
    }
  }

  Future<void> _deleteSelected() async {
    final entry = _selected;
    if (entry == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete recovery point?'),
        content: Text(
          'Delete the recovery point from ${_formatTimestamp(entry.createdAt)}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _working = true);
    try {
      await widget.store.delete(entry.id);
      await _loadEntries();
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      _showMessage('Could not delete this recovery point: $error');
    }
  }

  Future<void> _clearHistory() async {
    if (_entries.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear recovery history?'),
        content: const Text(
          'This permanently deletes all recovery points. The current session is not affected.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Clear history'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    setState(() => _working = true);
    try {
      await widget.store.clear();
      await _loadEntries();
    } catch (error) {
      if (!mounted) return;
      setState(() => _working = false);
      _showMessage('Could not clear recovery history: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return AlertDialog(
      title: const Text('Recovery history'),
      content: SizedBox(
        width: 460,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_entries.length} saved recovery point(s)',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: _working ? null : _createCheckpoint,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Save point'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Expanded(
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_entries.isEmpty)
              const Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.history, size: 36, color: Colors.white38),
                      SizedBox(height: 10),
                      Text('No recovery points yet'),
                      SizedBox(height: 4),
                      Text(
                        'Waffleish creates them as you work and when the app is backgrounded.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              )
            else
              Expanded(
                child: ListView.separated(
                  itemCount: _entries.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final entry = _entries[index];
                    return ListTile(
                      dense: true,
                      selected: entry.id == _selectedId,
                      leading: const Icon(Icons.restore),
                      title: Text(_formatTimestamp(entry.createdAt)),
                      subtitle: Text(
                        _entrySummary(entry),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => setState(() => _selectedId = entry.id),
                    );
                  },
                ),
              ),
            if (selected != null) ...[
              const Divider(height: 18),
              Text(
                'Selected point',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              Text(
                _entrySummary(selected),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                children: [
                  TextButton(
                    onPressed: _working ? null : _deleteSelected,
                    child: const Text('Delete'),
                  ),
                  TextButton(
                    onPressed: _working ? null : _compareSelected,
                    child: const Text('Compare'),
                  ),
                  FilledButton.icon(
                    onPressed: _working ? null : _restoreSelected,
                    icon: const Icon(Icons.restore, size: 18),
                    label: const Text('Restore'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _working || _entries.isEmpty ? null : _clearHistory,
          child: const Text('Clear history'),
        ),
        TextButton(
          onPressed: _working ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _RecoveryCompareDialog extends StatelessWidget {
  const _RecoveryCompareDialog({
    required this.name,
    required this.currentText,
    required this.recoveredText,
    required this.recoveredAt,
  });

  final String name;
  final String currentText;
  final String recoveredText;
  final DateTime recoveredAt;

  @override
  Widget build(BuildContext context) {
    final identical = currentText == recoveredText;
    return AlertDialog(
      title: Text('Compare · $name'),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              identical
                  ? 'The current and recovered text are identical.'
                  : 'The current and recovered text are different.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Recovery point: ${recoveredAt.toLocal()}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const Divider(height: 20),
            Expanded(
              child: ListView(
                children: [
                  Text(
                    'CURRENT VERSION',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    currentText.isEmpty ? '(Empty document)' : currentText,
                  ),
                  const Divider(height: 28),
                  Text(
                    'RECOVERED VERSION',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    recoveredText.isEmpty
                        ? '(Empty document)'
                        : recoveredText,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

class _FindReplaceDialog extends StatefulWidget {
  const _FindReplaceDialog({
    required this.countMatches,
    required this.onFindPrevious,
    required this.onFindNext,
    required this.onReplaceOne,
    required this.onReplaceAll,
  });

  final int Function(String query) countMatches;
  final void Function(String query) onFindPrevious;
  final void Function(String query) onFindNext;
  final void Function(String query, String replacement) onReplaceOne;
  final int Function(String query, String replacement) onReplaceAll;

  @override
  State<_FindReplaceDialog> createState() => _FindReplaceDialogState();
}

class _FindReplaceDialogState extends State<_FindReplaceDialog> {
  final _query = TextEditingController();
  final _replacement = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    _replacement.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.text;
    final replacement = _replacement.text;
    final matches = widget.countMatches(query);

    return AlertDialog(
      title: const Text('Find & Replace'),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('find-query-field'),
                controller: _query,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Find',
                  hintText: 'Text to find',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('replace-value-field'),
                controller: _replacement,
                decoration: const InputDecoration(
                  labelText: 'Replace with',
                  hintText: 'Replacement text',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '$matches matches',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.start,
                spacing: 6,
                runSpacing: 4,
                children: [
                  TextButton(
                    onPressed: query.isEmpty
                        ? null
                        : () => widget.onFindPrevious(query),
                    child: const Text('Previous'),
                  ),
                  TextButton(
                    onPressed:
                        query.isEmpty ? null : () => widget.onFindNext(query),
                    child: const Text('Next'),
                  ),
                  TextButton(
                    onPressed: query.isEmpty
                        ? null
                        : () {
                            widget.onReplaceOne(query, replacement);
                            setState(() {});
                          },
                    child: const Text('Replace'),
                  ),
                  FilledButton(
                    onPressed: query.isEmpty
                        ? null
                        : () {
                            widget.onReplaceAll(query, replacement);
                            setState(() {});
                          },
                    child: const Text('Replace all'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
