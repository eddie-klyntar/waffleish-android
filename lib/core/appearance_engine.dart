import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'appearance_catalog.dart';

class ResolvedAppearance {
  const ResolvedAppearance({required this.theme, required this.style, required this.palette,
    required this.geometry, required this.tokens, required this.isDark, required this.overrides});
  final ThemeDefinition theme;
  final StyleDefinition style;
  final Map<String, String> palette, geometry, overrides, tokens;
  final bool isDark;

  String token(String key, [String fallback = '']) => tokens[key] ?? fallback;
  bool get isGlass => style.layout.hasFlag('glass-chrome');
  bool get isBrutalist => style.layout.hasFlag('neo-brutalist') || style.layout.hasFlag('brutalist-mono') || style.layout.hasFlag('hardline') || style.layout.hasFlag('pixel-arcade');
  bool get isNeon => style.layout.hasFlag('neon-glow') || style.layout.hasFlag('vaporwave-grid') || style.layout.hasFlag('edge-glow');
  bool get isMonospaced => style.layout.hasFlag('monospaced-ui') || style.layout.hasFlag('crt-phosphor') ||
    style.layout.hasFlag('cyberdeck-grid') || style.layout.hasFlag('pixel-arcade');

  double metric(String key, double fallback, {double min = 0, double max = 200}) {
    final raw = geometry[key];
    if (raw == null || raw == 'none') {
      return fallback;
    }
    final match = RegExp(r'-?\d+(?:\.\d+)?').firstMatch(raw);
    if (match == null) {
      return fallback;
    }
    return double.tryParse(match.group(0)!)?.clamp(min, max).toDouble() ?? fallback;
  }
  Color color(String key, {Color? fallback}) =>
    parseAppearanceColor(token(key), fallback: fallback ?? const Color(0xFF000000));
  double get editorPadding => metric('--editor-padding', 16, min: 0, max: 48);
  double get tabHeight => metric('--tab-height', 36, min: 28, max: 52);
  double get tabGap => metric('--tab-gap', 4, min: 0, max: 12);
  double get tabRadius => metric('--tab-radius', 8, min: 0, max: 24);
  double get controlHeight => metric('--control-height', 40, min: 32, max: 56);
  double get borderWidth => metric('--border-width', 1, min: 0, max: 4);
  double get editorMaxWidth => metric('--editor-max-width', 0, min: 0, max: 1400);
  double get uiFontSize => metric('--font-size-ui', 13, min: 10, max: 20);

  ThemeData toThemeData({String interfaceFontFamily = ''}) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final accent = color('--color-accent', fallback: const Color(0xFF6750A4));
    final text = color('--text-primary', fallback: isDark ? Colors.white : Colors.black87);
    final surface = color('--bg-editor', fallback: isDark ? const Color(0xFF1D1D22) : Colors.white);
    final window = color('--bg-window', fallback: surface);
    final outline = color('--border-color', fallback: isDark ? const Color(0xFF393943) : const Color(0xFFD8D8DE));
    final focus = color('--border-focus', fallback: accent);
    final radius = isBrutalist ? 0.0 : metric('--radius-md', 8, min: 0, max: 24);
    final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness, surface: surface).copyWith(
      primary: accent, onPrimary: color('--text-button', fallback: Colors.white),
      secondary: color('--color-info', fallback: accent), onSecondary: text,
      surface: surface, onSurface: text,
      error: color('--color-error', fallback: const Color(0xFFCF6679)), onError: Colors.white);
    final font = interfaceFontFamily.isEmpty ? null : interfaceFontFamily;
    return ThemeData(
      useMaterial3: true, brightness: brightness, colorScheme: scheme,
      scaffoldBackgroundColor: window, canvasColor: color('--bg-menu', fallback: surface),
      cardColor: color('--bg-toolbar', fallback: surface), primaryColor: accent,
      dividerColor: color('--divider-color', fallback: outline), fontFamily: font,
      visualDensity: style.layout.hasFlag('compact-density') ? VisualDensity.compact : VisualDensity.standard,
      appBarTheme: AppBarTheme(
        backgroundColor: color('--bg-toolbar', fallback: window), foregroundColor: text,
        elevation: style.layout.hasFlag('floating-panels') ? 2 : 0, scrolledUnderElevation: 0,
        centerTitle: false, toolbarHeight: metric('--toolbar-height', 56, min: 48, max: 68),
        titleTextStyle: TextStyle(color: text, fontSize: metric('--font-size-ui', 14, min: 12, max: 20) + 2,
          fontWeight: FontWeight.w700, fontFamily: font)),
      iconTheme: IconThemeData(color: text),
      textSelectionTheme: TextSelectionThemeData(cursorColor: color('--color-caret', fallback: accent),
        selectionColor: color('--bg-selection', fallback: accent.withValues(alpha: .30)), selectionHandleColor: accent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: color('--bg-input', fallback: surface),
        hintStyle: TextStyle(color: color('--text-placeholder', fallback: text.withValues(alpha: .48))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: outline, width: borderWidth)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: focus, width: borderWidth == 0 ? 1 : borderWidth))),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(
        backgroundColor: color('--bg-button', fallback: accent), foregroundColor: color('--text-button', fallback: Colors.white),
        minimumSize: Size(0, controlHeight), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)))),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: Size(0, controlHeight), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)))),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        minimumSize: Size(0, controlHeight), side: BorderSide(color: outline, width: borderWidth),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)))),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: color('--bg-dialog', fallback: surface), modalBackgroundColor: color('--bg-dialog', fallback: surface),
        showDragHandle: true, shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(
          top: Radius.circular(isBrutalist ? 0 : metric('--radius-lg', 16, min: 0, max: 28))))),
      dialogTheme: DialogThemeData(backgroundColor: color('--bg-dialog', fallback: surface),
        surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius))),
      snackBarTheme: SnackBarThemeData(backgroundColor: color('--bg-notification', fallback: surface),
        contentTextStyle: TextStyle(color: text), behavior: SnackBarBehavior.floating),
      textTheme: ThemeData(brightness: brightness).textTheme.apply(bodyColor: text, displayColor: text, fontFamily: font));
  }
}

class AppearanceEngine {
  const AppearanceEngine._();
  static ResolvedAppearance resolve(AppearanceCatalog catalog, AppearanceSelection selection) {
    final theme = catalog.themeNamed(selection.themeName);
    final style = catalog.styleNamed(selection.styleName);
    // Desktop precedence: theme palette -> style geometry -> expressive palette -> user overrides.
    final palette = <String, String>{...theme.tokens};
    if (style.isExpressive) {
      palette.addAll(style.paletteTokens);
    }
    palette.addAll(selection.overrides);

    // Preserve the desktop cascade exactly:
    // theme palette -> style geometry -> expressive palette -> user overrides.
    final tokens = <String, String>{...theme.tokens, ...style.tokens};
    if (style.isExpressive) {
      tokens.addAll(style.paletteTokens);
    }
    tokens.addAll(selection.overrides);

    return ResolvedAppearance(
      theme: theme,
      style: style,
      palette: Map.unmodifiable(palette),
      geometry: Map.unmodifiable(style.tokens),
      tokens: Map.unmodifiable(tokens),
      isDark: style.isExpressive ? (style.paletteIsDark ?? theme.isDark) : theme.isDark,
      overrides: Map.unmodifiable(selection.overrides),
    );
  }
}

class AppearanceScope extends InheritedWidget {
  const AppearanceScope({required this.appearance, required super.child, super.key});
  final ResolvedAppearance appearance;
  static ResolvedAppearance of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppearanceScope>();
    if (scope == null) {
      throw FlutterError('AppearanceScope is missing above this widget.');
    }
    return scope.appearance;
  }
  @override
  bool updateShouldNotify(AppearanceScope oldWidget) =>
    appearance.theme.name != oldWidget.appearance.theme.name ||
    appearance.style.name != oldWidget.appearance.style.name ||
    appearance.palette != oldWidget.appearance.palette ||
    appearance.geometry != oldWidget.appearance.geometry;
}

Color parseAppearanceColor(String value, {Color fallback = const Color(0xFF000000)}) {
  final input = value.trim();
  if (input.isEmpty || input == 'none') {
    return fallback;
  }
  if (input == 'transparent') {
    return Colors.transparent;
  }
  final hex = RegExp(r'^#([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').firstMatch(input);
  if (hex != null) {
    var digits = hex.group(1)!;
    if (digits.length == 3) {
      digits = digits.split('').map((digit) => '$digit$digit').join();
    }
    if (digits.length == 6) {
      digits = 'FF$digits';
    }
    return Color(int.parse(digits, radix: 16));
  }
  final match = RegExp(r'^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*(?:,\s*([\d.]+))?\s*\)$').firstMatch(input);
  if (match == null) {
    return fallback;
  }
  return Color.fromRGBO(
    int.parse(match.group(1)!).clamp(0, 255).toInt(),
    int.parse(match.group(2)!).clamp(0, 255).toInt(),
    int.parse(match.group(3)!).clamp(0, 255).toInt(),
    (double.tryParse(match.group(4) ?? '1') ?? 1).clamp(0, 1).toDouble());
}

class AppearanceSurface extends StatelessWidget {
  const AppearanceSurface({required this.child, this.backgroundKey = '--bg-toolbar',
    this.radius = 0, this.padding = EdgeInsets.zero, this.border = true, this.elevated = false, super.key});
  final Widget child;
  final String backgroundKey;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool border, elevated;

  @override
  Widget build(BuildContext context) {
    final a = AppearanceScope.of(context);
    final flags = a.style.layout;
    final accent = a.color('--color-accent');
    final line = a.color('--border-color');
    final background = a.color(backgroundKey);
    final glass = a.isGlass;
    final surfaceColor = glass ? background.withValues(alpha: .76) : background;
    final hard = a.isBrutalist;
    final clay = flags.hasFlag('claymorphism');
    final skeuo = flags.hasFlag('skeuomorphic') || flags.hasFlag('classic-bevel');
    final chrome = flags.hasFlag('y2k-chrome') ||
        flags.hasFlag('metallic-panels') ||
        flags.hasFlag('iridescent-chrome');
    final aurora = flags.hasFlag('aurora-wash') || flags.hasFlag('plasma-desktop');
    final cutPaper = flags.hasFlag('cut-paper');
    final corner = hard ? 0.0 : (radius > 0 ? radius : a.metric('--radius-md', 8, min: 0, max: 28));
    final shadows = <BoxShadow>[];
    if (elevated && !flags.hasFlag('borderless')) {
      shadows.add(BoxShadow(
        color: Colors.black.withValues(alpha: a.isDark ? .20 : .10),
        blurRadius: cutPaper ? 0 : (clay ? 18 : 10),
        offset: cutPaper || hard ? const Offset(4, 4) : const Offset(0, 3),
      ));
    }
    if (a.isNeon) {
      shadows.add(BoxShadow(color: accent.withValues(alpha: .34), blurRadius: 16, spreadRadius: 1));
    }
    if (clay) {
      shadows.add(BoxShadow(
        color: Colors.white.withValues(alpha: a.isDark ? .035 : .72),
        blurRadius: 8,
        offset: const Offset(-3, -3),
      ));
    }
    final decoration = BoxDecoration(
      color: surfaceColor,
      gradient: skeuo
          ? LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [surfaceColor, background.withValues(alpha: .88)],
            )
          : chrome
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    surfaceColor,
                    accent.withValues(alpha: .16),
                    background.withValues(alpha: .92),
                  ],
                )
              : aurora
                  ? RadialGradient(
                      center: const Alignment(-.75, -.85),
                      radius: 1.6,
                      colors: [
                        accent.withValues(alpha: .26),
                        a.color('--color-info').withValues(alpha: .10),
                        surfaceColor,
                      ],
                    )
                  : null,
      borderRadius: BorderRadius.circular(corner),
      border: !border ? null : (flags.hasFlag('accent-rail') || flags.hasFlag('industrial-console'))
        ? Border(left: BorderSide(color: accent, width: 3), top: BorderSide(color: line, width: a.borderWidth),
            right: BorderSide(color: line, width: a.borderWidth), bottom: BorderSide(color: line, width: a.borderWidth))
        : Border.all(color: line, width: hard ? (a.borderWidth < 2 ? 2 : a.borderWidth) : a.borderWidth),
      boxShadow: shadows);
    Widget result = Container(padding: padding, decoration: decoration, child: child);
    if (glass) {
      result = ClipRRect(borderRadius: BorderRadius.circular(corner),
        child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: result));
    }
    return result;
  }
}
