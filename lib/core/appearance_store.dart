import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// A font imported by the user into Waffleish's private application storage.
class CustomFontRecord {
  const CustomFontRecord({
    required this.id,
    required this.name,
    required this.family,
    required this.fileName,
  });

  final String id;
  final String name;
  final String family;
  final String fileName;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'family': family,
        'fileName': fileName,
      };

  factory CustomFontRecord.fromJson(Map<String, Object?> json) {
    final id = json['id'] as String?;
    final name = json['name'] as String?;
    final family = json['family'] as String?;
    final fileName = json['fileName'] as String?;
    if (id == null ||
        name == null ||
        family == null ||
        fileName == null ||
        !RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(id) ||
        (fileName != 'font-$id.ttf' && fileName != 'font-$id.otf') ||
        family != 'WaffleishCustom_$id') {
      throw const FormatException('Invalid custom font record.');
    }
    return CustomFontRecord(
      id: id,
      name: name,
      family: family,
      fileName: fileName,
    );
  }
}

/// Typography preferences are independent from colour themes and UI styles.
class TypographySettings {
  TypographySettings({
    this.interfaceFontFamily = '',
    this.editorFontFamily = 'monospace',
    this.editorFontSize = 16,
    this.lineHeight = 1.55,
    this.letterSpacing = 0,
    this.horizontalMargin = 16,
    this.verticalMargin = 8,
    List<CustomFontRecord> customFonts = const [],
  }) : customFonts = List<CustomFontRecord>.unmodifiable(customFonts);

  final String interfaceFontFamily;
  final String editorFontFamily;
  final double editorFontSize;
  final double lineHeight;
  final double letterSpacing;
  final double horizontalMargin;
  final double verticalMargin;
  final List<CustomFontRecord> customFonts;

  TypographySettings copyWith({
    String? interfaceFontFamily,
    String? editorFontFamily,
    double? editorFontSize,
    double? lineHeight,
    double? letterSpacing,
    double? horizontalMargin,
    double? verticalMargin,
    List<CustomFontRecord>? customFonts,
  }) {
    return TypographySettings(
      interfaceFontFamily: interfaceFontFamily ?? this.interfaceFontFamily,
      editorFontFamily: editorFontFamily ?? this.editorFontFamily,
      editorFontSize: editorFontSize ?? this.editorFontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      horizontalMargin: horizontalMargin ?? this.horizontalMargin,
      verticalMargin: verticalMargin ?? this.verticalMargin,
      customFonts: customFonts ?? this.customFonts,
    );
  }

  Map<String, Object?> toJson() => {
        'schemaVersion': 1,
        'interfaceFontFamily': interfaceFontFamily,
        'editorFontFamily': editorFontFamily,
        'editorFontSize': editorFontSize,
        'lineHeight': lineHeight,
        'letterSpacing': letterSpacing,
        'horizontalMargin': horizontalMargin,
        'verticalMargin': verticalMargin,
        'customFonts': customFonts.map((font) => font.toJson()).toList(),
      };

  factory TypographySettings.fromJson(Map<String, dynamic> json) {
    final rawFonts = json['customFonts'];
    final fonts = <CustomFontRecord>[];
    if (rawFonts is List) {
      for (final item in rawFonts) {
        if (item is! Map) continue;
        try {
          fonts.add(
            CustomFontRecord.fromJson(Map<String, Object?>.from(item)),
          );
        } on FormatException {
          // Ignore malformed entries. The store also verifies their files.
        }
      }
    }

    double number(String key, double fallback, double min, double max) {
      final raw = json[key];
      final value = raw is num ? raw.toDouble() : fallback;
      return value.clamp(min, max).toDouble();
    }

    return TypographySettings(
      interfaceFontFamily: json['interfaceFontFamily'] as String? ?? '',
      editorFontFamily: json['editorFontFamily'] as String? ?? 'monospace',
      editorFontSize: number('editorFontSize', 16, 12, 32),
      lineHeight: number('lineHeight', 1.55, 1.1, 2.2),
      letterSpacing: number('letterSpacing', 0, -0.5, 1.5),
      horizontalMargin: number('horizontalMargin', 16, 8, 40),
      verticalMargin: number('verticalMargin', 8, 0, 32),
      customFonts: fonts,
    );
  }
}

/// Persists typography preferences and imported TrueType/OpenType font files.
///
/// Font files live only in the application's private support directory. They
/// are never installed into Android's system font directories.
class AppearanceStore {
  AppearanceStore({required this.directory});

  final Directory directory;

  static const int maxFontBytes = 20 * 1024 * 1024;
  static const int maxCustomFonts = 20;
  static const int maxTotalFontBytes = 100 * 1024 * 1024;

  Directory get _fontsDirectory => Directory('${directory.path}/custom-fonts');
  File get _settingsFile => File('${directory.path}/typography.json');
  File get _temporarySettingsFile =>
      File('${directory.path}/typography.json.tmp');

  Future<TypographySettings> load() async {
    await directory.create(recursive: true);
    await _fontsDirectory.create(recursive: true);

    TypographySettings settings;
    try {
      final decoded = jsonDecode(await _settingsFile.readAsString());
      if (decoded is! Map) throw const FormatException('Invalid settings.');
      settings = TypographySettings.fromJson(
        Map<String, dynamic>.from(decoded),
      );
    } catch (_) {
      return TypographySettings();
    }

    final validFonts = <CustomFontRecord>[];
    for (final font in settings.customFonts.take(maxCustomFonts)) {
      if (!_isSafeRecord(font)) continue;
      final file = File('${_fontsDirectory.path}/${font.fileName}');
      try {
        if (!await file.exists()) continue;
        final bytes = await file.readAsBytes();
        if (!isSupportedFontData(bytes)) continue;
        await _registerFontBytes(font.family, bytes);
        validFonts.add(font);
      } catch (_) {
        // A broken or removed custom font must not prevent the editor starting.
      }
    }

    final families = validFonts.map((font) => font.family).toSet();
    final restored = settings.copyWith(
      customFonts: validFonts,
      interfaceFontFamily: families.contains(settings.interfaceFontFamily)
          ? settings.interfaceFontFamily
          : '',
      editorFontFamily: settings.editorFontFamily == 'monospace' ||
              families.contains(settings.editorFontFamily)
          ? settings.editorFontFamily
          : 'monospace',
    );

    if (validFonts.length != settings.customFonts.length ||
        restored.interfaceFontFamily != settings.interfaceFontFamily ||
        restored.editorFontFamily != settings.editorFontFamily) {
      await save(restored);
    }
    return restored;
  }

  Future<void> save(TypographySettings settings) async {
    await directory.create(recursive: true);
    final contents = jsonEncode(settings.toJson());
    await _temporarySettingsFile.writeAsString(contents, flush: true);
    await _temporarySettingsFile.rename(_settingsFile.path);
  }

  Future<CustomFontRecord> importFont({
    required String sourceName,
    required Uint8List bytes,
    required List<CustomFontRecord> existingFonts,
  }) async {
    if (existingFonts.length >= maxCustomFonts) {
      throw StateError('Waffleish can store up to $maxCustomFonts custom fonts.');
    }
    if (bytes.isEmpty || bytes.length > maxFontBytes) {
      throw StateError('Choose a font file smaller than 20 MiB.');
    }
    if (!isSupportedFontData(bytes)) {
      throw const FormatException(
        'This file does not contain a supported TrueType/OpenType font.',
      );
    }

    var name = sourceName.trim();
    final dot = name.lastIndexOf('.');
    if (dot > 0) name = name.substring(0, dot);
    name = name.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    if (name.isEmpty) name = 'Custom font';

    await _fontsDirectory.create(recursive: true);
    var totalBytes = 0;
    for (final font in existingFonts) {
      if (!_isSafeRecord(font)) continue;
      final file = File('${_fontsDirectory.path}/${font.fileName}');
      if (await file.exists()) totalBytes += await file.length();
    }
    if (totalBytes + bytes.length > maxTotalFontBytes) {
      throw StateError('Custom fonts are limited to 100 MiB in total.');
    }

    final id = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final extension = sourceName.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf';
    final record = CustomFontRecord(
      id: id,
      name: name,
      family: 'WaffleishCustom_$id',
      fileName: 'font-$id.$extension',
    );
    final destination = File('${_fontsDirectory.path}/${record.fileName}');
    final temporary = File('${destination.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(destination.path);
    return record;
  }

  Future<void> registerFont(CustomFontRecord font) async {
    if (!_isSafeRecord(font)) {
      throw const FormatException('Invalid custom font reference.');
    }
    final file = File('${_fontsDirectory.path}/${font.fileName}');
    final bytes = await file.readAsBytes();
    if (!isSupportedFontData(bytes)) {
      throw const FormatException('The stored font file is invalid.');
    }
    await _registerFontBytes(font.family, bytes);
  }

  Future<void> deleteFont(CustomFontRecord font) async {
    if (!_isSafeRecord(font)) return;
    final file = File('${_fontsDirectory.path}/${font.fileName}');
    if (await file.exists()) await file.delete();
  }

  static bool isSupportedFontData(List<int> bytes) {
    if (bytes.length < 12) return false;
    final signature = String.fromCharCodes(bytes.take(4));
    return (bytes[0] == 0 &&
            bytes[1] == 1 &&
            bytes[2] == 0 &&
            bytes[3] == 0) ||
        signature == 'OTTO' ||
        signature == 'true' ||
        signature == 'typ1';
  }

  bool _isSafeRecord(CustomFontRecord font) =>
      RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(font.id) &&
      (font.fileName == 'font-${font.id}.ttf' ||
          font.fileName == 'font-${font.id}.otf') &&
      font.family == 'WaffleishCustom_${font.id}';

  Future<void> _registerFontBytes(String family, Uint8List bytes) async {
    final loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}
