import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/text_file_codec.dart';

void main() {
  group('TextFileCodec decoding', () {
    test('detects UTF-8 and normalizes CRLF without losing its style', () {
      final decoded = TextFileCodec.decode(
        Uint8List.fromList(utf8.encode('first\r\nsecond\r\n')),
      );

      expect(decoded.text, 'first\nsecond\n');
      expect(decoded.encoding, TextEncoding.utf8);
      expect(decoded.lineEnding, LineEnding.crlf);
      expect(decoded.hasBom, isFalse);
    });

    test('detects and strips a UTF-8 BOM', () {
      final decoded = TextFileCodec.decode(
        Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('café')]),
      );

      expect(decoded.text, 'café');
      expect(decoded.encoding, TextEncoding.utf8);
      expect(decoded.hasBom, isTrue);
    });

    test('detects UTF-16 little-endian and big-endian BOMs', () {
      final little = TextFileCodec.decode(
        Uint8List.fromList([0xFF, 0xFE, 0x41, 0x00, 0x0A, 0x00]),
      );
      final big = TextFileCodec.decode(
        Uint8List.fromList([0xFE, 0xFF, 0x00, 0x42, 0x00, 0x0D]),
      );

      expect(little.text, 'A\n');
      expect(little.encoding, TextEncoding.utf16Le);
      expect(little.hasBom, isTrue);
      expect(big.text, 'B\n');
      expect(big.encoding, TextEncoding.utf16Be);
      expect(big.lineEnding, LineEnding.cr);
    });

    test('detects BOM-less UTF-16 LE and BE text', () {
      for (final encoding in [
        TextEncoding.utf16Le,
        TextEncoding.utf16Be,
      ]) {
        final bytes = TextFileCodec.encode(
          'alpha\nbeta',
          encoding: encoding,
          lineEnding: LineEnding.cr,
        );
        final decoded = TextFileCodec.decode(bytes);

        expect(decoded.text, 'alpha\nbeta');
        expect(decoded.encoding, encoding);
        expect(decoded.lineEnding, LineEnding.cr);
        expect(decoded.hasBom, isFalse);
      }
    });

    test('requires an explicit legacy encoding for malformed UTF-8', () {
      final bytes = Uint8List.fromList([0x63, 0x61, 0x66, 0xE9]);

      expect(
        () => TextFileCodec.decode(bytes),
        throwsA(isA<FormatException>()),
      );

      expect(
        TextFileCodec.decode(
          bytes,
          fallbackEncoding: TextEncoding.windows1252,
        ).text,
        'café',
      );
      expect(
        TextFileCodec.decode(
          bytes,
          fallbackEncoding: TextEncoding.iso88591,
        ).text,
        'café',
      );
    });

    test('detects standalone CR and LF line endings', () {
      expect(
        TextFileCodec.decode(Uint8List.fromList(utf8.encode('a\rb\r')))
            .lineEnding,
        LineEnding.cr,
      );
      expect(
        TextFileCodec.decode(Uint8List.fromList(utf8.encode('a\nb\n')))
            .lineEnding,
        LineEnding.lf,
      );
    });

    test('rejects incomplete UTF-16 code units', () {
      expect(
        () => TextFileCodec.decode(Uint8List.fromList([0xFF, 0xFE, 0x41])),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects malformed UTF-16 surrogate pairs', () {
      expect(
        () => TextFileCodec.decode(
          Uint8List.fromList([0xFF, 0xFE, 0x00, 0xD8]),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TextFileCodec.decode(
          Uint8List.fromList([0xFF, 0xFE, 0x00, 0xDC]),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('TextFileCodec encoding', () {
    test('round-trips UTF-8, BOM, and all supported newline styles', () {
      for (final lineEnding in LineEnding.values) {
        final source = 'one\ntwo\ncafé';
        final bytes = TextFileCodec.encode(
          source,
          encoding: TextEncoding.utf8,
          lineEnding: lineEnding,
          hasBom: true,
        );
        final decoded = TextFileCodec.decode(bytes);

        expect(decoded.text, source);
        expect(decoded.lineEnding, lineEnding);
        expect(decoded.hasBom, isTrue);
      }
    });

    test('round-trips UTF-16 LE and BE including supplementary characters', () {
      for (final encoding in [
        TextEncoding.utf16Le,
        TextEncoding.utf16Be,
      ]) {
        final bytes = TextFileCodec.encode(
          'Hello 🌍\nsecond',
          encoding: encoding,
          lineEnding: LineEnding.crlf,
          hasBom: true,
        );
        final decoded = TextFileCodec.decode(bytes);

        expect(decoded.text, 'Hello 🌍\nsecond');
        expect(decoded.encoding, encoding);
        expect(decoded.lineEnding, LineEnding.crlf);
        expect(decoded.hasBom, isTrue);
      }
    });

    test('round-trips Windows-1252 punctuation and ISO-8859-1', () {
      final windowsBytes = TextFileCodec.encode(
        '“café” — €',
        encoding: TextEncoding.windows1252,
        lineEnding: LineEnding.lf,
      );
      final latinBytes = TextFileCodec.encode(
        'café',
        encoding: TextEncoding.iso88591,
        lineEnding: LineEnding.lf,
      );

      expect(
        TextFileCodec.decode(
          windowsBytes,
          fallbackEncoding: TextEncoding.windows1252,
        ).text,
        '“café” — €',
      );
      expect(
        TextFileCodec.decode(
          latinBytes,
          fallbackEncoding: TextEncoding.iso88591,
        ).text,
        'café',
      );
    });

    test('does not silently replace characters unavailable in legacy encodings', () {
      expect(
        () => TextFileCodec.encode(
          'snowman ☃',
          encoding: TextEncoding.windows1252,
          lineEnding: LineEnding.lf,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TextFileCodec.encode(
          'euro €',
          encoding: TextEncoding.iso88591,
          lineEnding: LineEnding.lf,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
