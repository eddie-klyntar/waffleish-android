import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

class ThemeDefinition {
  const ThemeDefinition({required this.name, required this.family, required this.isDark, required this.tokens});
  final String name;
  final String family;
  final bool isDark;
  final Map<String, String> tokens;
  String get id => appearanceId(name);
  factory ThemeDefinition.fromJson(Map<String, dynamic> json) => ThemeDefinition(
    name: json['name'] as String, family: json['family'] as String,
    isDark: json['isDark'] as bool, tokens: Map<String, String>.from(json['tokens'] as Map));
}

class StyleLayout {
  const StyleLayout({
    this.tabPlacement = 'top', this.tabMode = 'standard', this.toolbarMode = 'icons',
    this.showToolbar = true, this.showSidebar = false, this.showStatusBar = true,
    this.showMenuBar = true, this.centeredEditor = false, this.pinnedRail = false,
    this.dualView = false, this.singleDocMode = false, this.reducedMotion = false,
    this.classFlags = const <String>[],
  });
  final String tabPlacement, tabMode, toolbarMode;
  final bool showToolbar, showSidebar, showStatusBar, showMenuBar, centeredEditor;
  final bool pinnedRail, dualView, singleDocMode, reducedMotion;
  final List<String> classFlags;
  bool hasFlag(String flag) => classFlags.contains(flag);
  factory StyleLayout.fromJson(Map<String, dynamic> json) => StyleLayout(
    tabPlacement: json['tabPlacement'] as String? ?? 'top',
    tabMode: json['tabMode'] as String? ?? 'standard',
    toolbarMode: json['toolbarMode'] as String? ?? 'icons',
    showToolbar: json['showToolbar'] as bool? ?? true,
    showSidebar: json['showSidebar'] as bool? ?? false,
    showStatusBar: json['showStatusBar'] as bool? ?? true,
    showMenuBar: json['showMenuBar'] as bool? ?? true,
    centeredEditor: json['centeredEditor'] as bool? ?? false,
    pinnedRail: json['pinnedRail'] as bool? ?? false,
    dualView: json['dualView'] as bool? ?? false,
    singleDocMode: json['singleDocMode'] as bool? ?? false,
    reducedMotion: json['reducedMotion'] as bool? ?? false,
    classFlags: List<String>.from(json['classFlags'] as List? ?? const []));
}

class StyleDefinition {
  const StyleDefinition({
    required this.name, required this.family, required this.description,
    required this.category, required this.paletteMode, required this.tokens,
    required this.paletteTokens, required this.layout, required this.aestheticGroup,
    this.paletteIsDark,
  });
  final String name, family, description, category, paletteMode, aestheticGroup;
  final Map<String, String> tokens, paletteTokens;
  final StyleLayout layout;
  final bool? paletteIsDark;
  String get id => appearanceId(name);
  bool get isExpressive => category == 'expressive';
  factory StyleDefinition.fromJson(Map<String, dynamic> json) => StyleDefinition(
    name: json['name'] as String, family: json['family'] as String,
    description: json['description'] as String? ?? '',
    category: json['category'] as String? ?? 'structural',
    paletteMode: json['paletteMode'] as String? ?? 'theme',
    tokens: Map<String, String>.from(json['tokens'] as Map),
    paletteTokens: Map<String, String>.from(json['paletteTokens'] as Map? ?? const {}),
    layout: StyleLayout.fromJson(Map<String, dynamic>.from(json['layout'] as Map? ?? const {})),
    aestheticGroup: json['aestheticGroup'] as String? ?? json['family'] as String? ?? 'Structural',
    paletteIsDark: json['paletteIsDark'] as bool?,
  );
}

class AppearanceCatalog {
  const AppearanceCatalog({required this.themes, required this.styles});
  static const assetPaths = <String>[
    'assets/appearance/catalogue_parts/part00.txt',
    'assets/appearance/catalogue_parts/part01.txt',
    'assets/appearance/catalogue_parts/part02.txt',
    'assets/appearance/catalogue_parts/part03.txt',
    'assets/appearance/catalogue_parts/part04.txt',
    'assets/appearance/catalogue_parts/part05.txt',
    'assets/appearance/catalogue_parts/part06.txt',
    'assets/appearance/catalogue_parts/part07.txt',
    'assets/appearance/catalogue_parts/part08.txt',
    'assets/appearance/catalogue_parts/part09.txt',
    'assets/appearance/catalogue_parts/part10.txt',
    'assets/appearance/catalogue_parts/part11.txt',
    'assets/appearance/catalogue_parts/part12.txt',
    'assets/appearance/catalogue_parts/part13.txt',
    'assets/appearance/catalogue_parts/part14.txt',
    'assets/appearance/catalogue_parts/part15.txt',
    'assets/appearance/catalogue_parts/part16.txt',
    'assets/appearance/catalogue_parts/part17.txt',
  ];
  static const expectedThemeCount = 100, expectedStyleCount = 162;
  static Future<AppearanceCatalog>? _cached;

  /// The built-in catalogue is immutable, so decode the bundled asset once.
  /// Reusing this future avoids repeating 18 asset reads for each app instance.
  static Future<AppearanceCatalog> load() => _cached ??= _load();

  static const expectedStructuralStyleCount = 115, expectedExpressiveStyleCount = 47;
  final List<ThemeDefinition> themes;
  final List<StyleDefinition> styles;

  ThemeDefinition themeNamed(String name) => themes.firstWhere((item) => item.name == name,
    orElse: () => themes.firstWhere((item) => item.name == 'Obsidian'));
  StyleDefinition styleNamed(String name) => styles.firstWhere((item) => item.name == name,
    orElse: () => styles.firstWhere((item) => item.name == 'Classic Notepad'));

  static Future<AppearanceCatalog> _load() async {
    final encodedParts = await Future.wait(assetPaths.map(rootBundle.loadString));
    final compressedBytes = base64.decode(encodedParts.join().trim());
    final decoded = jsonDecode(utf8.decode(gzip.decode(compressedBytes)));
    if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
      throw const FormatException('The appearance catalogue version is unsupported.');
    }

    // Compact transport preserves the full desktop definitions without repeating
    // token property names 10,000+ times in the bundled Android asset.
    final themeKeys = List<String>.from(decoded['themeKeys'] as List);
    final styleKeys = List<String>.from(decoded['styleKeys'] as List);
    final paletteKeys = List<String>.from(decoded['paletteKeys'] as List);
    const layoutKeys = <String>[
      'tabPlacement', 'tabMode', 'toolbarMode', 'showToolbar', 'showSidebar',
      'showStatusBar', 'showMenuBar', 'centeredEditor', 'pinnedRail', 'dualView',
      'singleDocMode', 'reducedMotion', 'classFlags',
    ];
    Map<String, String> expandTokens(List<String> keys, dynamic values) =>
        Map<String, String>.fromIterables(keys, List<String>.from(values as List));

    final rawThemes = decoded['themes'];
    final rawStyles = decoded['styles'];
    if (rawThemes is! List || rawStyles is! List) {
      throw const FormatException('The appearance catalogue is incomplete.');
    }
    final themes = rawThemes.map((entry) {
      final row = List<dynamic>.from(entry as List);
      return ThemeDefinition.fromJson({
        'name': row[0], 'family': row[1], 'isDark': row[2],
        'tokens': expandTokens(themeKeys, row[3]),
      });
    }).toList(growable: false);
    final styles = rawStyles.map((entry) {
      final row = List<dynamic>.from(entry as List);
      return StyleDefinition.fromJson({
        'name': row[0], 'family': row[1], 'description': row[2],
        'category': row[3], 'paletteMode': row[4], 'aestheticGroup': row[5],
        'tokens': expandTokens(styleKeys, row[6]),
        'paletteTokens': expandTokens(paletteKeys, row[7]),
        'paletteIsDark': row[8],
        'layout': Map<String, dynamic>.fromIterables(
          layoutKeys, List<dynamic>.from(row[9] as List),
        ),
      });
    }).toList(growable: false);
    final catalog = AppearanceCatalog(themes: themes, styles: styles);
    catalog.validate();
    return catalog;
  }

  void validate() {
    if (themes.length != expectedThemeCount || styles.length != expectedStyleCount) {
      throw FormatException('Catalogue parity mismatch: ${themes.length} themes and ${styles.length} styles.');
    }
    if (themes.any((theme) => theme.tokens.length != 55)) {
      throw const FormatException('A theme is missing palette tokens.');
    }
    final structural = styles.where((style) => !style.isExpressive).length;
    final expressive = styles.where((style) => style.isExpressive).length;
    if (structural != expectedStructuralStyleCount || expressive != expectedExpressiveStyleCount) {
      throw FormatException('Style parity mismatch: $structural structural and $expressive expressive styles.');
    }
    final themeNames = themes.map((item) => item.name).toSet();
    final styleNames = styles.map((item) => item.name).toSet();
    final themeIds = themes.map((item) => item.id).toSet();
    final styleIds = styles.map((item) => item.id).toSet();
    if (themeNames.length != themes.length || styleNames.length != styles.length ||
        themeIds.length != themes.length || styleIds.length != styles.length) {
      throw const FormatException('Built-in appearance names and generated IDs must be unique.');
    }
    if (styles.any((item) => !item.isExpressive && item.paletteMode != 'theme')) {
      throw const FormatException('Structural styles must inherit the selected theme palette.');
    }
    if (styles.any((item) => item.isExpressive && (item.paletteMode != 'style' || item.paletteTokens.length < 55))) {
      throw const FormatException('An expressive style is missing its complete palette.');
    }
  }
}

String appearanceId(String name) => name.toLowerCase()
  .replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

class AppearanceSelection {
  const AppearanceSelection({this.themeName = 'Obsidian', this.styleName = 'Classic Notepad',
    this.overrides = const <String, String>{}});
  final String themeName, styleName;
  final Map<String, String> overrides;
  AppearanceSelection copyWith({String? themeName, String? styleName, Map<String, String>? overrides}) =>
    AppearanceSelection(themeName: themeName ?? this.themeName, styleName: styleName ?? this.styleName,
      overrides: overrides ?? this.overrides);
  Map<String, Object?> toJson() => {'schemaVersion': 1, 'themeName': themeName,
    'styleName': styleName, 'overrides': overrides};
  factory AppearanceSelection.fromJson(Map<String, dynamic> json) {
    final raw = json['overrides'];
    return AppearanceSelection(themeName: json['themeName'] as String? ?? 'Obsidian',
      styleName: json['styleName'] as String? ?? 'Classic Notepad',
      overrides: raw is Map ? Map<String, String>.from(raw) : const <String, String>{});
  }
}

class AppearanceSelectionStore {
  AppearanceSelectionStore({required this.directory});
  final Directory directory;
  File get _file => File('${directory.path}/appearance-selection.json');
  File get _temporaryFile => File('${directory.path}/appearance-selection.json.tmp');

  Future<AppearanceSelection> load(AppearanceCatalog catalog) async {
    try {
      final decoded = jsonDecode(await _file.readAsString());
      if (decoded is! Map) {
        throw const FormatException('Invalid appearance settings.');
      }
      final saved = AppearanceSelection.fromJson(Map<String, dynamic>.from(decoded));
      return saved.copyWith(
        themeName: catalog.themes.any((item) => item.name == saved.themeName) ? saved.themeName : 'Obsidian',
        styleName: catalog.styles.any((item) => item.name == saved.styleName) ? saved.styleName : 'Classic Notepad');
    } catch (_) {
      return const AppearanceSelection();
    }
  }

  Future<void> save(AppearanceSelection selection) async {
    await directory.create(recursive: true);
    await _temporaryFile.writeAsString(jsonEncode(selection.toJson()), flush: true);
    await _temporaryFile.rename(_file.path);
  }
}
