/// Small, document-local plain-text suggestion engine.
/// It intentionally does not parse or execute source code.
class SmartCompletion {
  static const _ignored = <String>{
    'and', 'are', 'for', 'from', 'the', 'this', 'that', 'then', 'with',
    'true', 'false', 'null', 'return', 'class', 'const', 'final', 'void',
    'function', 'import', 'export', 'public', 'private', 'static', 'var',
  };

  static List<String> suggestions(String text, String prefix, {int limit = 6}) {
    if (prefix.length < 2) return const [];
    final counts = <String, int>{};
    final displayWords = <String, String>{};
    final expression = RegExp(r'[\p{L}_$][\p{L}\p{N}_$-]{1,79}', unicode: true);
    for (final match in expression.allMatches(text)) {
      final word = match.group(0)!;
      final lower = word.toLowerCase();
      if (!_ignored.contains(lower) && lower.startsWith(prefix.toLowerCase()) && lower != prefix.toLowerCase()) {
        displayWords.putIfAbsent(lower, () => word);
        counts[lower] = (counts[lower] ?? 0) + 1;
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final byFrequency = counts[b]!.compareTo(counts[a]!);
        return byFrequency != 0 ? byFrequency : displayWords[a]!.compareTo(displayWords[b]!);
      });
    return keys.take(limit).map((key) => displayWords[key]!).toList(growable: false);
  }

  static String? prefixBeforeCursor(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    final before = text.substring(0, cursor);
    final match = RegExp(r'[\p{L}_$][\p{L}\p{N}_$-]*$', unicode: true).firstMatch(before);
    return match?.group(0);
  }
}
