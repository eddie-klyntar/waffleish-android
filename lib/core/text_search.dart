/// Case-insensitive-by-default search helpers for plain-text documents.
class TextSearch {
  const TextSearch._();

  static List<int> findAll(
    String text,
    String query, {
    bool caseSensitive = false,
  }) {
    if (query.isEmpty) {
      return const [];
    }

    final source = caseSensitive ? text : text.toLowerCase();
    final needle = caseSensitive ? query : query.toLowerCase();
    final matches = <int>[];
    var offset = 0;

    while (offset <= source.length - needle.length) {
      final index = source.indexOf(needle, offset);
      if (index < 0) {
        break;
      }
      matches.add(index);
      offset = index + needle.length;
    }
    return matches;
  }

  static int? findNext(
    String text,
    String query, {
    int fromOffset = 0,
    bool wrap = true,
    bool caseSensitive = false,
  }) {
    final matches = findAll(
      text,
      query,
      caseSensitive: caseSensitive,
    );
    if (matches.isEmpty) {
      return null;
    }

    final start = fromOffset.clamp(0, text.length);
    for (final match in matches) {
      if (match >= start) {
        return match;
      }
    }
    return wrap ? matches.first : null;
  }

  static int? findPrevious(
    String text,
    String query, {
    required int beforeOffset,
    bool wrap = true,
    bool caseSensitive = false,
  }) {
    final matches = findAll(
      text,
      query,
      caseSensitive: caseSensitive,
    );
    if (matches.isEmpty) {
      return null;
    }

    final boundary = beforeOffset.clamp(0, text.length);
    for (var index = matches.length - 1; index >= 0; index--) {
      if (matches[index] < boundary) {
        return matches[index];
      }
    }
    return wrap ? matches.last : null;
  }

  static ReplaceAllResult replaceAll(
    String text,
    String query,
    String replacement, {
    bool caseSensitive = false,
  }) {
    final matches = findAll(
      text,
      query,
      caseSensitive: caseSensitive,
    );
    if (matches.isEmpty || query.isEmpty) {
      return ReplaceAllResult(text: text, replacements: 0);
    }

    final buffer = StringBuffer();
    var cursor = 0;
    for (final match in matches) {
      buffer
        ..write(text.substring(cursor, match))
        ..write(replacement);
      cursor = match + query.length;
    }
    buffer.write(text.substring(cursor));

    return ReplaceAllResult(
      text: buffer.toString(),
      replacements: matches.length,
    );
  }
}

class ReplaceAllResult {
  const ReplaceAllResult({
    required this.text,
    required this.replacements,
  });

  final String text;
  final int replacements;
}
