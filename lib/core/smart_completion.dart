/// Lightweight, document-local completion for plain-text editing.
///
/// This is intentionally a small lexical helper, not a language parser. It
/// never reads another open document and never changes text on its own.
enum SmartCompletionKind {
  word,
  declaration,
  markupTag,
  cssClass,
}

class SmartCompletionItem {
  const SmartCompletionItem({
    required this.label,
    required this.insertText,
    required this.kind,
  });

  final String label;
  final String insertText;
  final SmartCompletionKind kind;
}

class SmartCompletion {
  static const _ignored = <String>{
    'and', 'are', 'for', 'from', 'the', 'this', 'that', 'then', 'with',
    'true', 'false', 'null', 'return', 'class', 'const', 'final', 'void',
    'function', 'import', 'export', 'public', 'private', 'static', 'var',
  };

  static const _markupExtensions = <String>{
    'html', 'htm', 'xhtml', 'xml', 'svg', 'jsx', 'tsx', 'vue', 'svelte',
  };

  static const _cssExtensions = <String>{
    'css', 'scss', 'sass', 'less',
  };

  static const _commonMarkupTags = <String>{
    'a', 'article', 'aside', 'audio', 'b', 'blockquote', 'body', 'br',
    'button', 'canvas', 'caption', 'code', 'col', 'data', 'datalist', 'dd',
    'details', 'dialog', 'div', 'dl', 'dt', 'em', 'embed', 'fieldset',
    'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3', 'h4', 'h5',
    'h6', 'head', 'header', 'hr', 'html', 'i', 'iframe', 'img', 'input',
    'label', 'legend', 'li', 'link', 'main', 'meta', 'nav', 'ol', 'option',
    'p', 'picture', 'pre', 'progress', 'script', 'section', 'select',
    'small', 'source', 'span', 'strong', 'style', 'summary', 'svg', 'table',
    'tbody', 'td', 'template', 'textarea', 'tfoot', 'th', 'thead', 'time',
    'title', 'tr', 'track', 'ul', 'video', 'wbr',
  };

  static bool supportsMarkup(String documentName) =>
      _markupExtensions.contains(_extensionOf(documentName));

  static bool supportsCss(String documentName) =>
      _cssExtensions.contains(_extensionOf(documentName));

  static String _extensionOf(String documentName) {
    final name = documentName.toLowerCase().split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1);
  }

  /// Returns ranked suggestions for the active document and cursor context.
  ///
  /// Markup tag suggestions are offered after an unfinished tag name. CSS
  /// classes are offered inside a class attribute or after a selector dot.
  /// Other contexts combine recurring words with declarations from this file.
  static List<SmartCompletionItem> complete({
    required String text,
    required String prefix,
    required int cursor,
    required String documentName,
    int limit = 6,
  }) {
    if (cursor < 0 || cursor > text.length || prefix.isEmpty || limit <= 0) {
      return const [];
    }

    final before = text.substring(0, cursor);
    if (supportsMarkup(documentName) &&
        RegExp(r'<\/?[A-Za-z][A-Za-z0-9:_-]*$').hasMatch(before)) {
      return _simpleSuggestions(
        _markupNames(text),
        prefix,
        SmartCompletionKind.markupTag,
        limit,
      );
    }

    final inClassAttribute = RegExp(
      r"""(?:class|className)\s*=\s*["'][^"']*$""",
      caseSensitive: false,
    ).hasMatch(before);
    final dot = before.lastIndexOf('.');
    final afterDot = dot < 0 ? '' : before.substring(dot + 1);
    final inCssSelector = dot >= 0 &&
        RegExp(r'^[A-Za-z_][A-Za-z0-9_-]*
      return _simpleSuggestions(
        _classNames(text),
        prefix,
        SmartCompletionKind.cssClass,
        limit,
      );
    }

    if (prefix.length < 2) return const [];
    return _identifierSuggestions(text, prefix, limit);
  }

  /// Backwards-compatible word-only API retained for existing callers.
  static List<String> suggestions(String text, String prefix, {int limit = 6}) {
    return _identifierSuggestions(text, prefix, limit)
        .map((item) => item.label)
        .toList(growable: false);
  }

  static String? prefixBeforeCursor(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    final match = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]*$',
      unicode: true,
    ).firstMatch(before);
    return match?.group(0);
  }

  static List<SmartCompletionItem> _identifierSuggestions(
    String text,
    String prefix,
    int limit,
  ) {
    final counts = <String, int>{};
    final displayWords = <String, String>{};
    final expression = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]{1,79}',
      unicode: true,
    );
    for (final match in expression.allMatches(text)) {
      final word = match.group(0)!;
      final lower = word.toLowerCase();
      if (!_ignored.contains(lower)) {
        displayWords.putIfAbsent(lower, () => word);
        counts[lower] = (counts[lower] ?? 0) + 1;
      }
    }

    final candidates = <String, SmartCompletionItem>{};
    for (final entry in displayWords.entries) {
      if (entry.key.startsWith(prefix.toLowerCase()) &&
          entry.key != prefix.toLowerCase()) {
        candidates[entry.key] = SmartCompletionItem(
          label: entry.value,
          insertText: entry.value,
          kind: SmartCompletionKind.word,
        );
      }
    }

    final declarations = RegExp(
      r'\b(?:const|let|var|function|class|interface|type|enum|struct|trait|def|fn|func|val|object|namespace|module)\s+([A-Za-z_$][A-Za-z0-9_$]*)',
    );
    for (final match in declarations.allMatches(text)) {
      final name = match.group(1)!;
      final lower = name.toLowerCase();
      if (lower.startsWith(prefix.toLowerCase()) &&
          lower != prefix.toLowerCase()) {
        candidates[lower] = SmartCompletionItem(
          label: name,
          insertText: name,
          kind: SmartCompletionKind.declaration,
        );
      }
    }

    final result = candidates.values.toList()
      ..sort((a, b) {
        final aPriority = a.kind == SmartCompletionKind.declaration ? 0 : 1;
        final bPriority = b.kind == SmartCompletionKind.declaration ? 0 : 1;
        if (aPriority != bPriority) return aPriority.compareTo(bPriority);
        final byFrequency = (counts[b.label.toLowerCase()] ?? 0)
            .compareTo(counts[a.label.toLowerCase()] ?? 0);
        return byFrequency != 0 ? byFrequency : a.label.compareTo(b.label);
      });
    return result.take(limit).toList(growable: false);
  }

  static Set<String> _markupNames(String text) {
    final names = <String>{..._commonMarkupTags};
    final expression = RegExp(r'<\/?\s*([A-Za-z][A-Za-z0-9:_-]*)');
    for (final match in expression.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static Set<String> _classNames(String text) {
    final names = <String>{};
    final attributes = RegExp(
      r"""(?:class|className)\s*=\s*["']([^"']*)["']?""",
      caseSensitive: false,
    );
    for (final match in attributes.allMatches(text)) {
      names.addAll(
        match.group(1)!.split(RegExp(r'\s+')).where((name) => name.isNotEmpty),
      );
    }

    final selectors = RegExp(r'\.([A-Za-z_][A-Za-z0-9_-]*)');
    for (final match in selectors.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static List<SmartCompletionItem> _simpleSuggestions(
    Set<String> values,
    String prefix,
    SmartCompletionKind kind,
    int limit,
  ) {
    final normalizedPrefix = prefix.toLowerCase();
    final matches = values
        .where((value) =>
            value.toLowerCase().startsWith(normalizedPrefix) &&
            value.toLowerCase() != normalizedPrefix)
        .toList()
      ..sort((a, b) => a.compareTo(b));
    return matches
        .take(limit)
        .map((value) => SmartCompletionItem(
              label: value,
              insertText: value,
              kind: kind,
            ))
        .toList(growable: false);
  }
}
).hasMatch(afterDot) &&
        before[dot - 1 < 0 ? 0 : dot - 1] != '.' &&
        before[dot - 1 < 0 ? 0 : dot - 1] != r'
      return _simpleSuggestions(
        _classNames(text),
        prefix,
        SmartCompletionKind.cssClass,
        limit,
      );
    }

    if (prefix.length < 2) return const [];
    return _identifierSuggestions(text, prefix, limit);
  }

  /// Backwards-compatible word-only API retained for existing callers.
  static List<String> suggestions(String text, String prefix, {int limit = 6}) {
    return _identifierSuggestions(text, prefix, limit)
        .map((item) => item.label)
        .toList(growable: false);
  }

  static String? prefixBeforeCursor(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    final match = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]*$',
      unicode: true,
    ).firstMatch(before);
    return match?.group(0);
  }

  static List<SmartCompletionItem> _identifierSuggestions(
    String text,
    String prefix,
    int limit,
  ) {
    final counts = <String, int>{};
    final displayWords = <String, String>{};
    final expression = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]{1,79}',
      unicode: true,
    );
    for (final match in expression.allMatches(text)) {
      final word = match.group(0)!;
      final lower = word.toLowerCase();
      if (!_ignored.contains(lower)) {
        displayWords.putIfAbsent(lower, () => word);
        counts[lower] = (counts[lower] ?? 0) + 1;
      }
    }

    final candidates = <String, SmartCompletionItem>{};
    for (final entry in displayWords.entries) {
      if (entry.key.startsWith(prefix.toLowerCase()) &&
          entry.key != prefix.toLowerCase()) {
        candidates[entry.key] = SmartCompletionItem(
          label: entry.value,
          insertText: entry.value,
          kind: SmartCompletionKind.word,
        );
      }
    }

    final declarations = RegExp(
      r'\b(?:const|let|var|function|class|interface|type|enum|struct|trait|def|fn|func|val|object|namespace|module)\s+([A-Za-z_$][A-Za-z0-9_$]*)',
    );
    for (final match in declarations.allMatches(text)) {
      final name = match.group(1)!;
      final lower = name.toLowerCase();
      if (lower.startsWith(prefix.toLowerCase()) &&
          lower != prefix.toLowerCase()) {
        candidates[lower] = SmartCompletionItem(
          label: name,
          insertText: name,
          kind: SmartCompletionKind.declaration,
        );
      }
    }

    final result = candidates.values.toList()
      ..sort((a, b) {
        final aPriority = a.kind == SmartCompletionKind.declaration ? 0 : 1;
        final bPriority = b.kind == SmartCompletionKind.declaration ? 0 : 1;
        if (aPriority != bPriority) return aPriority.compareTo(bPriority);
        final byFrequency = (counts[b.label.toLowerCase()] ?? 0)
            .compareTo(counts[a.label.toLowerCase()] ?? 0);
        return byFrequency != 0 ? byFrequency : a.label.compareTo(b.label);
      });
    return result.take(limit).toList(growable: false);
  }

  static Set<String> _markupNames(String text) {
    final names = <String>{..._commonMarkupTags};
    final expression = RegExp(r'<\/?\s*([A-Za-z][A-Za-z0-9:_-]*)');
    for (final match in expression.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static Set<String> _classNames(String text) {
    final names = <String>{};
    final attributes = RegExp(
      r"""(?:class|className)\s*=\s*["']([^"']*)["']?""",
      caseSensitive: false,
    );
    for (final match in attributes.allMatches(text)) {
      names.addAll(
        match.group(1)!.split(RegExp(r'\s+')).where((name) => name.isNotEmpty),
      );
    }

    final selectors = RegExp(r'\.([A-Za-z_][A-Za-z0-9_-]*)');
    for (final match in selectors.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static List<SmartCompletionItem> _simpleSuggestions(
    Set<String> values,
    String prefix,
    SmartCompletionKind kind,
    int limit,
  ) {
    final normalizedPrefix = prefix.toLowerCase();
    final matches = values
        .where((value) =>
            value.toLowerCase().startsWith(normalizedPrefix) &&
            value.toLowerCase() != normalizedPrefix)
        .toList()
      ..sort((a, b) => a.compareTo(b));
    return matches
        .take(limit)
        .map((value) => SmartCompletionItem(
              label: value,
              insertText: value,
              kind: kind,
            ))
        .toList(growable: false);
  }
}
;
    final lowerBefore = before.toLowerCase();
    final inlineStyleStart = lowerBefore.lastIndexOf('<style');
    final inlineStyleEnd = lowerBefore.lastIndexOf('</style');
    final inInlineStyle = supportsMarkup(documentName) &&
        inlineStyleStart >= 0 &&
        inlineStyleStart > inlineStyleEnd;

    if ((supportsMarkup(documentName) || supportsCss(documentName)) &&
        (inClassAttribute ||
            ((supportsCss(documentName) || inInlineStyle) && inCssSelector))) {
      return _simpleSuggestions(
        _classNames(text),
        prefix,
        SmartCompletionKind.cssClass,
        limit,
      );
    }

    if (prefix.length < 2) return const [];
    return _identifierSuggestions(text, prefix, limit);
  }

  /// Backwards-compatible word-only API retained for existing callers.
  static List<String> suggestions(String text, String prefix, {int limit = 6}) {
    return _identifierSuggestions(text, prefix, limit)
        .map((item) => item.label)
        .toList(growable: false);
  }

  static String? prefixBeforeCursor(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    final match = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]*$',
      unicode: true,
    ).firstMatch(before);
    return match?.group(0);
  }

  static List<SmartCompletionItem> _identifierSuggestions(
    String text,
    String prefix,
    int limit,
  ) {
    final counts = <String, int>{};
    final displayWords = <String, String>{};
    final expression = RegExp(
      r'[\p{L}_$][\p{L}\p{N}_$-]{1,79}',
      unicode: true,
    );
    for (final match in expression.allMatches(text)) {
      final word = match.group(0)!;
      final lower = word.toLowerCase();
      if (!_ignored.contains(lower)) {
        displayWords.putIfAbsent(lower, () => word);
        counts[lower] = (counts[lower] ?? 0) + 1;
      }
    }

    final candidates = <String, SmartCompletionItem>{};
    for (final entry in displayWords.entries) {
      if (entry.key.startsWith(prefix.toLowerCase()) &&
          entry.key != prefix.toLowerCase()) {
        candidates[entry.key] = SmartCompletionItem(
          label: entry.value,
          insertText: entry.value,
          kind: SmartCompletionKind.word,
        );
      }
    }

    final declarations = RegExp(
      r'\b(?:const|let|var|function|class|interface|type|enum|struct|trait|def|fn|func|val|object|namespace|module)\s+([A-Za-z_$][A-Za-z0-9_$]*)',
    );
    for (final match in declarations.allMatches(text)) {
      final name = match.group(1)!;
      final lower = name.toLowerCase();
      if (lower.startsWith(prefix.toLowerCase()) &&
          lower != prefix.toLowerCase()) {
        candidates[lower] = SmartCompletionItem(
          label: name,
          insertText: name,
          kind: SmartCompletionKind.declaration,
        );
      }
    }

    final result = candidates.values.toList()
      ..sort((a, b) {
        final aPriority = a.kind == SmartCompletionKind.declaration ? 0 : 1;
        final bPriority = b.kind == SmartCompletionKind.declaration ? 0 : 1;
        if (aPriority != bPriority) return aPriority.compareTo(bPriority);
        final byFrequency = (counts[b.label.toLowerCase()] ?? 0)
            .compareTo(counts[a.label.toLowerCase()] ?? 0);
        return byFrequency != 0 ? byFrequency : a.label.compareTo(b.label);
      });
    return result.take(limit).toList(growable: false);
  }

  static Set<String> _markupNames(String text) {
    final names = <String>{..._commonMarkupTags};
    final expression = RegExp(r'<\/?\s*([A-Za-z][A-Za-z0-9:_-]*)');
    for (final match in expression.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static Set<String> _classNames(String text) {
    final names = <String>{};
    final attributes = RegExp(
      r"""(?:class|className)\s*=\s*["']([^"']*)["']?""",
      caseSensitive: false,
    );
    for (final match in attributes.allMatches(text)) {
      names.addAll(
        match.group(1)!.split(RegExp(r'\s+')).where((name) => name.isNotEmpty),
      );
    }

    final selectors = RegExp(r'\.([A-Za-z_][A-Za-z0-9_-]*)');
    for (final match in selectors.allMatches(text)) {
      names.add(match.group(1)!);
    }
    return names;
  }

  static List<SmartCompletionItem> _simpleSuggestions(
    Set<String> values,
    String prefix,
    SmartCompletionKind kind,
    int limit,
  ) {
    final normalizedPrefix = prefix.toLowerCase();
    final matches = values
        .where((value) =>
            value.toLowerCase().startsWith(normalizedPrefix) &&
            value.toLowerCase() != normalizedPrefix)
        .toList()
      ..sort((a, b) => a.compareTo(b));
    return matches
        .take(limit)
        .map((value) => SmartCompletionItem(
              label: value,
              insertText: value,
              kind: kind,
            ))
        .toList(growable: false);
  }
}
