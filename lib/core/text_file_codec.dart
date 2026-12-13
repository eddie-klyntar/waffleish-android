import 'dart:convert';
import 'dart:typed_data';

enum TextEncoding {
  utf8,
  utf16Le,
  utf16Be,
  windows1252,
  iso88591;

  String get label => switch (this) {
        TextEncoding.utf8 => 'UTF-8',
        TextEncoding.utf16Le => 'UTF-16 LE',
        TextEncoding.utf16Be => 'UTF-16 BE',
        TextEncoding.windows1252 => 'Windows-1252',
        TextEncoding.iso88591 => 'ISO-8859-1',
      };

  static TextEncoding? fromName(String? name) {
    for (final value in TextEncoding.values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

enum LineEnding {
  lf('\n', 'LF'),
  crlf('\r\n', 'CRLF'),
  cr('\r', 'CR');

  const LineEnding(this.sequence, this.label);

  final String sequence;
  final String label;

  static LineEnding fromName(String? name) {
    for (final value in LineEnding.values) {
      if (value.name == name) return value;
    }
    return LineEnding.lf;
  }
}

class DecodedText {
  const DecodedText({
    required this.text,
    required this.encoding,
    required this.lineEnding,
    required this.hasBom,
  });

  final String text;
  final TextEncoding encoding;
  final LineEnding lineEnding;
  final bool hasBom;
}

/// Detects and round-trips common plain-text encodings and newline styles.
///
/// Text is normalized to LF while it is being edited. The source newline style
/// is retained separately and restored when bytes are written.
abstract final class TextFileCodec {
  static const List<int> _windows1252High = [
    0x20AC,  0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
    0x02C6,  0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
    0x0090,  0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
    0x02DC,  0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
  ];

  static DecodedText decode(
    Uint8List bytes, {
    TextEncoding? fallbackEncoding,
  }) {
    var encoding = fallbackEncoding ?? TextEncoding.utf8;
    var hasBom = false;
    var offset = 0;

    if (fallbackEncoding == null && _startsWith(bytes, [0xEF, 0xBB, 0xBF])) {
      hasBom = true;
      offset = 3;
      encoding = TextEncoding.utf8;
    } else if (fallbackEncoding == null &&
        _startsWith(bytes, [0xFF, 0xFE])) {
      hasBom = true;
      offset = 2;
      encoding = TextEncoding.utf16Le;
    } else if (fallbackEncoding == null &&
        _startsWith(bytes, [0xFE, 0xFF])) {
      hasBom = true;
      offset = 2;
      encoding = TextEncoding.utf16Be;
    } else if (fallbackEncoding == null) {
      encoding = _detectUtf16WithoutBom(bytes) ?? TextEncoding.utf8;
    }

    final payload = Uint8List.sublistView(bytes, offset);
    final decoded = switch (encoding) {
      TextEncoding.utf8 => _decodeUtf8(payload),
      TextEncoding.utf16Le => _decodeUtf16(payload, littleEndian: true),
      TextEncoding.utf16Be => _decodeUtf16(payload, littleEndian: false),
      TextEncoding.windows1252 => _decodeWindows1252(payload),
      TextEncoding.iso88591 => String.fromCharCodes(payload),
    };

    final lineEnding = detectLineEnding(decoded);
    return DecodedText(
      text: normalizeLineEndings(decoded),
      encoding: encoding,
      lineEnding: lineEnding,
      hasBom: hasBom,
    );
  }

  static Uint8List encode(
    String text, {
    required TextEncoding encoding,
    required LineEnding lineEnding,
    bool hasBom = false,
  }) {
    final normalized = normalizeLineEndings(text);
    final diskText = normalized.replaceAll('\n', lineEnding.sequence);

    return switch (encoding) {
      TextEncoding.utf8 => _encodeUtf8(diskText, hasBom: hasBom),
      TextEncoding.utf16Le =>
        _encodeUtf16(diskText, littleEndian: true, hasBom: hasBom),
      TextEncoding.utf16Be =>
        _encodeUtf16(diskText, littleEndian: false, hasBom: hasBom),
      TextEncoding.windows1252 => _encodeWindows1252(diskText),
      TextEncoding.iso88591 => _encodeLatin1(diskText),
    };
  }

  static LineEnding detectLineEnding(String text) {
    var lf = 0;
    var crlf = 0;
    var cr = 0;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) == 0x0D) {
        if (i + 1 < text.length && text.codeUnitAt(i + 1) == 0x0A) {
          crlf++;
          i++;
        } else {
          cr++;
        }
      } else if (text.codeUnitAt(i) == 0x0A) {
        lf++;
      }
    }

    if (crlf == 0 && cr == 0 && lf == 0) return LineEnding.lf;
    if (crlf >= lf && crlf >= cr) return LineEnding.crlf;
    if (cr > lf) return LineEnding.cr;
    return LineEnding.lf;
  }

  static String normalizeLineEndings(String text) =>
      text.replaceAll(RegExp(r'\r\n|\r|\n'), '\n');

  static TextEncoding? _detectUtf16WithoutBom(Uint8List bytes) {
    if (bytes.length < 4 || bytes.length.isOdd) return null;

    final pairs = bytes.length ~/ 2;
    var evenZeros = 0;
    var oddZeros = 0;
    for (var i = 0; i < bytes.length; i += 2) {
      if (bytes[i] == 0) evenZeros++;
      if (bytes[i + 1] == 0) oddZeros++;
    }

    final likelyZeros = (pairs * 0.6).ceil();
    final fewZeros = (pairs * 0.2).floor();
    if (oddZeros >= likelyZeros && evenZeros <= fewZeros) {
      return TextEncoding.utf16Le;
    }
    if (evenZeros >= likelyZeros && oddZeros <= fewZeros) {
      return TextEncoding.utf16Be;
    }
    return null;
  }

  static bool _startsWith(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static String _decodeUtf8(Uint8List bytes) {
    try {
      return utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      throw const FormatException(
        'This file is not valid UTF-8. Choose Windows-1252 or ISO-8859-1 to open it.',
      );
    }
  }

  static String _decodeUtf16(
    Uint8List bytes, {
    required bool littleEndian,
  }) {
    if (bytes.length.isOdd) {
      throw const FormatException('UTF-16 file contains an incomplete code unit.');
    }
    final units = <int>[];
    for (var i = 0; i < bytes.length; i += 2) {
      final first = bytes[i];
      final second = bytes[i + 1];
      units.add(littleEndian ? first | (second << 8) : (first << 8) | second);
    }
    for (var i = 0; i < units.length; i++) {
      final unit = units[i];
      if (unit >= 0xD800 && unit <= 0xDBFF) {
        if (i + 1 >= units.length ||
            units[i + 1] < 0xDC00 ||
            units[i + 1] > 0xDFFF) {
          throw const FormatException('UTF-16 file contains an invalid surrogate pair.');
        }
        i++;
      } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
        throw const FormatException('UTF-16 file contains an invalid surrogate pair.');
      }
    }
    return String.fromCharCodes(units);
  }

  static String _decodeWindows1252(Uint8List bytes) {
    final codePoints = <int>[];
    for (final byte in bytes) {
      if (byte >= 0x80 && byte <= 0x9F) {
        codePoints.add(_windows1252High[byte - 0x80]);
      } else {
        codePoints.add(byte);
      }
    }
    return String.fromCharCodes(codePoints);
  }

  static Uint8List _encodeUtf8(String text, {required bool hasBom}) {
    final encoded = utf8.encode(text);
    if (!hasBom) return Uint8List.fromList(encoded);
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...encoded]);
  }

  static Uint8List _encodeUtf16(
    String text, {
    required bool littleEndian,
    required bool hasBom,
  }) {
    final bytes = <int>[];
    if (hasBom) {
      bytes.addAll(littleEndian ? [0xFF, 0xFE] : [0xFE, 0xFF]);
    }
    for (final unit in text.codeUnits) {
      final low = unit & 0xFF;
      final high = (unit >> 8) & 0xFF;
      bytes.addAll(littleEndian ? [low, high] : [high, low]);
    }
    return Uint8List.fromList(bytes);
  }

  static Uint8List _encodeWindows1252(String text) {
    final bytes = <int>[];
    for (final unit in text.codeUnits) {
      if (unit <= 0x7F || (unit >= 0xA0 && unit <= 0xFF)) {
        bytes.add(unit);
        continue;
      }
      final index = _windows1252High.indexOf(unit);
      if (index < 0) {
        final code = unit.toRadixString(16).toUpperCase().padLeft(4, '0');
        throw FormatException(
          'The character U+$code cannot be saved as Windows-1252.',
        );
      }
      bytes.add(index + 0x80);
    }
    return Uint8List.fromList(bytes);
  }

  static Uint8List _encodeLatin1(String text) {
    final bytes = <int>[];
    for (final unit in text.codeUnits) {
      if (unit > 0xFF) {
        final code = unit.toRadixString(16).toUpperCase().padLeft(4, '0');
        throw FormatException(
          'The character U+$code cannot be saved as ISO-8859-1.',
        );
      }
      bytes.add(unit);
    }
    return Uint8List.fromList(bytes);
  }
}
