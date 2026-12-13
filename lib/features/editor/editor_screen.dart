import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/editor_document.dart';
import '../../core/pairing_text_input_formatter.dart';
import '../../core/session_store.dart';
import '../../core/smart_completion.dart';

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key});

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> with WidgetsBindingObserver {
  final _editor = TextEditingController();
  final _focus = FocusNode();
  final _documents = <EditorDocument>[];
  Timer? _autosave;
  Timer? _autosaveMaxWait;
  SessionStore? _sessionStore;
  int _activeIndex = 0;
  double _fontSize = 16;
  bool _smartSuggestions = true;
  bool _pairDelimiters = true;
  bool _loading = true;
  List<String> _suggestions = const [];

  EditorDocument? get _active => _documents.isEmpty ? null : _documents[_activeIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _restoreSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelScheduledPersistence();
    unawaited(_persistSession());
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
      unawaited(_persistSession());
    }
  }

  EditorDocument _blankDocument() => EditorDocument(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: 'Untitled ${_documents.length + 1}',
        content: '',
      );

  Future<void> _restoreSession() async {
    try {
      final directory = await getApplicationSupportDirectory();
      final store = SessionStore(directory: directory);
      _sessionStore = store;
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
      _documents.add(_blankDocument());
    }
    _editor.text = _active!.content;
    if (mounted) {
      setState(() => _loading = false);
      // Persist even a newly-created blank session, so the session file is
      // always present before the first background/termination event.
      unawaited(_persistSession());
    }
  }

  Future<void> _persistSession() async {
    if (_loading || _documents.isEmpty) {
      return;
    }

    try {
      var store = _sessionStore;
      if (store == null) {
        store = SessionStore(directory: await getApplicationSupportDirectory());
        _sessionStore = store;
      }

      await store.save(SessionSnapshot(
        documents: _documents,
        activeIndex: _activeIndex,
      ));
    } catch (error) {
      // Session recovery is best-effort; the user-selected export is separate.
      debugPrint('Waffleish session save failed: $error');
    }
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
    _documents[_activeIndex] = _documents[_activeIndex].copyWith(
      content: value,
      isDirty: true,
    );
    final cursor = _editor.selection.isValid ? _editor.selection.baseOffset : value.length;
    final prefix = SmartCompletion.prefixBeforeCursor(value, cursor) ?? '';
    setState(() {
      _suggestions = _smartSuggestions
          ? SmartCompletion.suggestions(value, prefix)
          : const [];
    });
    _schedulePersistence();
  }

  void _activate(int index) {
    if (index < 0 || index >= _documents.length) {
      return;
    }
    setState(() {
      _activeIndex = index;
      _editor.text = _documents[index].content;
      _editor.selection = TextSelection.collapsed(offset: _editor.text.length);
      _suggestions = const [];
    });
    unawaited(_persistSession());
  }

  void _newDocument() {
    setState(() {
      _documents.add(_blankDocument());
      _activeIndex = _documents.length - 1;
      _editor.clear();
      _suggestions = const [];
    });
    _focus.requestFocus();
    unawaited(_persistSession());
  }

  Future<void> _openDocuments() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'txt', 'text', 'srt', 'vtt', 'md', 'csv', 'log', 'json',
          'xml', 'html', 'css', 'js', 'dart', 'go', 'py',
        ],
      );
      if (!mounted || files.isEmpty) {
        return;
      }
      for (final file in files) {
        final content = utf8.decode(await file.readAsBytes(), allowMalformed: true);
        if (!mounted) {
          return;
        }
        final found = _documents.indexWhere((doc) => doc.name == file.name && doc.content == content);
        if (found >= 0) {
          _activate(found);
          continue;
        }
        setState(() {
          _documents.add(EditorDocument(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            name: file.name,
            content: content,
          ));
          _activeIndex = _documents.length - 1;
          _editor.text = content;
          _suggestions = const [];
        });
      }
      unawaited(_persistSession());
      _focus.requestFocus();
    } catch (error) {
      _message('Could not open file: $error');
    }
  }

  Future<void> _saveDocument() async {
    final document = _active;
    if (document == null) {
      return;
    }
    final suggestedName = document.name.toLowerCase().endsWith('.txt')
        ? document.name
        : '${document.name}.txt';
    try {
      final location = await FilePicker.saveFile(
        dialogTitle: 'Save document',
        fileName: suggestedName,
        mimeType: 'text/plain',
        bytes: Uint8List.fromList(utf8.encode(document.content)),
      );
      if (!mounted || location == null) {
        return;
      }
      final index = _documents.indexWhere((item) => item.id == document.id);
      if (index < 0) {
        return;
      }
      final savedName = location.pathSegments.isEmpty
          ? suggestedName
          : Uri.decodeComponent(location.pathSegments.last);
      setState(() {
        _documents[index] = document.copyWith(
          name: savedName,
          uri: location.toString(),
          isDirty: false,
        );
      });
      unawaited(_persistSession());
      _message('Saved $savedName');
    } catch (error) {
      _message('Could not save file: $error');
    }
  }

  void _insertSuggestion(String suggestion) {
    final value = _editor.value;
    final cursor = value.selection.isValid ? value.selection.baseOffset : value.text.length;
    final prefix = SmartCompletion.prefixBeforeCursor(value.text, cursor) ?? '';
    final start = cursor - prefix.length;
    final text = value.text.replaceRange(start, cursor, suggestion);
    _editor.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + suggestion.length),
    );
    _onTextChanged(text);
    _focus.requestFocus();
  }

  Future<void> _closeDocument(int index) async {
    final document = _documents[index];
    if (document.isDirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Unsaved changes'),
          content: Text('Close ${document.name} and discard its unsaved changes?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
          ],
        ),
      );
      if (!mounted || discard != true) {
        return;
      }
    }
    setState(() {
      _documents.removeAt(index);
      if (_documents.isEmpty) {
        _documents.add(_blankDocument());
      }
      if (index < _activeIndex) {
        _activeIndex--;
      }
      if (_activeIndex >= _documents.length) {
        _activeIndex = _documents.length - 1;
      }
      _activeIndex = math.max(0, _activeIndex);
      _editor.text = _documents[_activeIndex].content;
      _suggestions = const [];
    });
    unawaited(_persistSession());
  }

  void _findNext(String query) {
    if (query.isEmpty) {
      return;
    }
    final text = _editor.text;
    final start = _editor.selection.isValid ? _editor.selection.end : 0;
    var index = text.toLowerCase().indexOf(query.toLowerCase(), start);
    if (index < 0) {
      index = text.toLowerCase().indexOf(query.toLowerCase());
    }
    if (index < 0) {
      _message('No matches found');
      return;
    }
    _editor.selection = TextSelection(baseOffset: index, extentOffset: index + query.length);
    _focus.requestFocus();
  }

  Future<void> _showFind() async {
    final query = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Find in document'),
        content: TextField(
          controller: query,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Search text'),
          onSubmitted: (value) => _findNext(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              _findNext(query.text);
              Navigator.pop(context);
            },
            child: const Text('Find next'),
          ),
        ],
      ),
    );
    query.dispose();
  }

  void _message(String text) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<void> _showSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: const Color(0xFF1A1921),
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
                    setState(() => _smartSuggestions = value);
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
                Row(children: [
                  const Text('Editor text size'),
                  const Spacer(),
                  Text('${_fontSize.round()} sp'),
                ]),
                Slider(
                  value: _fontSize,
                  min: 12,
                  max: 28,
                  divisions: 16,
                  onChanged: (value) {
                    setState(() => _fontSize = value);
                    refresh(() {});
                  },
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

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('waffleish', style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.5)),
          Text(document.name, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white54)),
        ]),
        actions: [
          IconButton(tooltip: 'New document', onPressed: _newDocument, icon: const Icon(Icons.add)),
          IconButton(tooltip: 'Open file', onPressed: _openDocuments, icon: const Icon(Icons.folder_open_outlined)),
          IconButton(tooltip: 'Save / export', onPressed: _saveDocument, icon: const Icon(Icons.save_outlined)),
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'find': _showFind(); break;
                case 'settings': _showSettings(); break;
                case 'close': _closeDocument(_activeIndex); break;
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'find', child: ListTile(leading: Icon(Icons.search), title: Text('Find'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'settings', child: ListTile(leading: Icon(Icons.tune), title: Text('Minimal settings'), contentPadding: EdgeInsets.zero)),
              PopupMenuItem(value: 'close', child: ListTile(leading: Icon(Icons.close), title: Text('Close document'), contentPadding: EdgeInsets.zero)),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        if (_documents.length > 1) _documentStrip(),
        if (_suggestions.isNotEmpty) _suggestionStrip(),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              controller: _editor,
              focusNode: _focus,
              expands: true,
              minLines: null,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              inputFormatters: [PairingTextInputFormatter(enabled: _pairDelimiters)],
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              onChanged: _onTextChanged,
              style: TextStyle(fontFamily: 'monospace', fontSize: _fontSize, height: 1.55,
                  color: const Color(0xFFE8E5EF)),
              decoration: InputDecoration(
                hintText: 'Start writing…',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.25)),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.only(top: 8, bottom: 24),
              ),
            ),
          ),
        ),
        _statusBar(lines, words, text.length, document),
      ]),
    );
  }

  Widget _documentStrip() => SizedBox(
        height: 46,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          scrollDirection: Axis.horizontal,
          itemCount: _documents.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) {
            final doc = _documents[index];
            final selected = index == _activeIndex;
            return InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => _activate(index),
              child: Container(
                padding: const EdgeInsets.only(left: 11, right: 4),
                decoration: BoxDecoration(
                  color: selected ? const Color(0xFF282631) : const Color(0xFF19181F),
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: selected ? const Color(0xFF66569B) : const Color(0xFF292832)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (doc.isDirty) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.circle, size: 7, color: Color(0xFFB7A4FF))),
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 145), child: Text(doc.name, overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: selected ? Colors.white : Colors.white60))),
                  const SizedBox(width: 4),
                  InkWell(onTap: () => _closeDocument(index), child: const Padding(padding: EdgeInsets.all(5), child: Icon(Icons.close, size: 14, color: Colors.white54))),
                ]),
              ),
            );
          },
        ),
      );

  Widget _suggestionStrip() => SizedBox(
        height: 42,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          scrollDirection: Axis.horizontal,
          itemCount: _suggestions.length,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (context, index) => ActionChip(
            label: Text(_suggestions[index], style: const TextStyle(fontSize: 12)),
            visualDensity: VisualDensity.compact,
            onPressed: () => _insertSuggestion(_suggestions[index]),
          ),
        ),
      );

  Widget _statusBar(int lineCount, int wordCount, int characters, EditorDocument document) => Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: const BoxDecoration(
          color: Color(0xFF15141B),
          border: Border(top: BorderSide(color: Color(0xFF292832))),
        ),
        child: Row(children: [
          Text(document.isDirty ? 'Modified' : 'Saved',
              style: TextStyle(fontSize: 11, color: document.isDirty ? const Color(0xFFB7A4FF) : Colors.white38)),
          const Spacer(),
          Text('$lineCount lines  ·  $wordCount words  ·  $characters chars',
              style: const TextStyle(fontSize: 10, color: Colors.white38)),
        ]),
      );
}
