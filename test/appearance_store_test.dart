import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/core/appearance_store.dart';

void main() {
  group('TypographySettings', () {
    test('round-trips independent interface and editor typography', () {
      final original = TypographySettings(
        interfaceFontFamily: 'WaffleishCustom_abc123',
        editorFontFamily: 'monospace',
        editorFontSize: 19,
        lineHeight: 1.72,
        letterSpacing: 0.15,
        horizontalMargin: 24,
        verticalMargin: 12,
        customFonts: const [
          CustomFontRecord(
            id: 'abc123',
            name: 'Example Sans',
            family: 'WaffleishCustom_abc123',
            fileName: 'font-abc123.ttf',
          ),
        ],
      );

      final restored = TypographySettings.fromJson(original.toJson());
      expect(restored.interfaceFontFamily, original.interfaceFontFamily);
      expect(restored.editorFontFamily, original.editorFontFamily);
      expect(restored.editorFontSize, 19);
      expect(restored.lineHeight, 1.72);
      expect(restored.letterSpacing, 0.15);
      expect(restored.horizontalMargin, 24);
      expect(restored.verticalMargin, 12);
      expect(restored.customFonts.single.name, 'Example Sans');
    });

    test('clamps persisted numeric values to supported ranges', () {
      final restored = TypographySettings.fromJson({
        'editorFontSize': 100,
        'lineHeight': 0.1,
        'letterSpacing': 20,
        'horizontalMargin': 500,
        'verticalMargin': -10,
      });

      expect(restored.editorFontSize, 32);
      expect(restored.lineHeight, 1.1);
      expect(restored.letterSpacing, 1.5);
      expect(restored.horizontalMargin, 40);
      expect(restored.verticalMargin, 0);
    });

    test('ignores malformed custom font metadata', () {
      final restored = TypographySettings.fromJson({
        'customFonts': [
          {'id': '../escape', 'name': 'Bad', 'family': 'Bad', 'fileName': '../bad.ttf'},
          {'id': 'safe1', 'name': 'Safe', 'family': 'WrongFamily', 'fileName': 'font-safe1.ttf'},
        ],
      });

      expect(restored.customFonts, isEmpty);
    });
  });

  group('AppearanceStore', () {
    late Directory tempDirectory;
    late AppearanceStore store;

    setUp(() async {
      tempDirectory = await Directory.systemTemp.createTemp('waffleish-appearance-');
      store = AppearanceStore(directory: tempDirectory);
    });

    tearDown(() async {
      if (await tempDirectory.exists()) {
        await tempDirectory.delete(recursive: true);
      }
    });

    test('returns usable defaults when settings do not exist', () async {
      final settings = await store.load();
      expect(settings.interfaceFontFamily, isEmpty);
      expect(settings.editorFontFamily, 'monospace');
      expect(settings.editorFontSize, 16);
      expect(settings.lineHeight, 1.55);
      expect(settings.customFonts, isEmpty);
    });

    test('persists typography preferences atomically', () async {
      final settings = TypographySettings(
        interfaceFontFamily: 'WaffleishCustom_font1',
        editorFontFamily: 'monospace',
        editorFontSize: 20,
        lineHeight: 1.8,
        letterSpacing: 0.1,
        horizontalMargin: 30,
        verticalMargin: 14,
      );

      await store.save(settings);
      final restored = await store.load();

      // A selected custom font without its font record/file safely falls back.
      expect(restored.interfaceFontFamily, isEmpty);
      expect(restored.editorFontSize, 20);
      expect(restored.lineHeight, 1.8);
      expect(restored.horizontalMargin, 30);
      expect(restored.verticalMargin, 14);
      expect(await File('${tempDirectory.path}/typography.json.tmp').exists(), isFalse);
    });

    test('imports a validated font into private storage with a generated path', () async {
      final bytes = Uint8List.fromList([
        0, 1, 0, 0, // TrueType sfnt signature
        0, 1, 0, 0, 0, 0, 0, 0,
        1, 2, 3, 4,
      ]);
      final font = await store.importFont(
        sourceName: 'Studio_Sans.ttf',
        bytes: bytes,
        existingFonts: const [],
      );

      expect(font.name, 'Studio Sans');
      expect(font.family, startsWith('WaffleishCustom_'));
      expect(font.fileName, 'font-${font.id}.ttf');
      final stored = File('${tempDirectory.path}/custom-fonts/${font.fileName}');
      expect(await stored.readAsBytes(), bytes);
    });

    test('rejects non-font files and files over the size limit', () async {
      await expectLater(
        store.importFont(
          sourceName: 'image.ttf',
          bytes: Uint8List.fromList(List<int>.filled(16, 0)),
          existingFonts: const [],
        ),
        throwsFormatException,
      );

      await expectLater(
        store.importFont(
          sourceName: 'large.ttf',
          bytes: Uint8List(AppearanceStore.maxFontBytes + 1),
          existingFonts: const [],
        ),
        throwsStateError,
      );
    });
  });

  test('recognizes supported TrueType and OpenType signatures', () {
    expect(
      AppearanceStore.isSupportedFontData(
        Uint8List.fromList([0, 1, 0, 0, ...List<int>.filled(8, 0)]),
      ),
      isTrue,
    );
    expect(
      AppearanceStore.isSupportedFontData(
        Uint8List.fromList('OTTOxxxx1234'.codeUnits),
      ),
      isTrue,
    );
    expect(
      AppearanceStore.isSupportedFontData(
        Uint8List.fromList('NOPExxxx1234'.codeUnits),
      ),
      isFalse,
    );
  });
}
