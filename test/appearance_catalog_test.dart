import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:waffleish/core/appearance_catalog.dart';
import 'package:waffleish/core/appearance_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppearanceCatalog catalog;
  setUpAll(() async { catalog = await AppearanceCatalog.load(); });

  test('reuses the decoded immutable catalogue', () async {
    expect(await AppearanceCatalog.load(), same(catalog));
  });

  test('ports the complete desktop catalogues', () {
    expect(catalog.themes, hasLength(100));
    expect(catalog.styles, hasLength(162));
    expect(catalog.styles.where((s) => !s.isExpressive), hasLength(115));
    expect(catalog.styles.where((s) => s.isExpressive), hasLength(47));
    expect(catalog.themes.map((t) => t.name).toSet(), hasLength(100));
    expect(catalog.styles.map((s) => s.name).toSet(), hasLength(162));
    expect(catalog.themes.every((t) => t.tokens.length == 55), isTrue);
  });

  test('structural styles inherit the selected theme palette', () {
    final theme = catalog.themeNamed('Graphite');
    final resolved = AppearanceEngine.resolve(catalog,
      const AppearanceSelection(themeName: 'Graphite', styleName: 'Editorial Column'));
    expect(resolved.style.isExpressive, isFalse);
    expect(resolved.palette['--color-accent'], theme.tokens['--color-accent']);
    expect(resolved.palette['--bg-window'], theme.tokens['--bg-window']);
    expect(resolved.geometry['--editor-max-width'],
      catalog.styleNamed('Editorial Column').tokens['--editor-max-width']);
  });

  test('expressive styles own palette without mutating the selected theme', () {
    final style = catalog.styleNamed('Neo-Brutalist Pop');
    final resolved = AppearanceEngine.resolve(catalog,
      const AppearanceSelection(themeName: 'Obsidian', styleName: 'Neo-Brutalist Pop'));
    expect(style.isExpressive, isTrue);
    expect(style.paletteTokens.length, greaterThanOrEqualTo(55));
    expect(resolved.palette['--color-accent'], style.paletteTokens['--color-accent']);
    expect(resolved.theme.name, 'Obsidian');
    expect(resolved.isDark, style.paletteIsDark);
  });

  test('theme and style selections are independent values', () {
    const base = AppearanceSelection(themeName: 'Obsidian', styleName: 'Classic Notepad');
    expect(base.copyWith(themeName: 'Porcelain').styleName, base.styleName);
    expect(base.copyWith(styleName: 'Bauhaus Geometry').themeName, base.themeName);
  });

  test('colour parser handles hex and rgba values', () {
    expect(parseAppearanceColor('#123456'), const Color(0xFF123456));
    expect(parseAppearanceColor('#abc'), const Color(0xFFAABBCC));
    expect((parseAppearanceColor('rgba(10, 20, 30, 0.5)').a * 255).round(), 128);
  });

  test('selected theme and style persist independently', () async {
    final dir = await Directory.systemTemp.createTemp('waffleish-selection-');
    addTearDown(() => dir.delete(recursive: true));
    final store = AppearanceSelectionStore(directory: dir);
    const value = AppearanceSelection(themeName: 'Gallery White', styleName: 'CRT Phosphor',
      overrides: {'--color-accent': '#ff00aa'});
    await store.save(value);
    final restored = await store.load(catalog);
    expect(restored.themeName, value.themeName);
    expect(restored.styleName, value.styleName);
    expect(restored.overrides['--color-accent'], '#ff00aa');
  });
}
