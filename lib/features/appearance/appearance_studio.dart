import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/appearance_catalog.dart';
import '../../core/appearance_engine.dart';

class AppearanceStudio extends StatefulWidget {
  const AppearanceStudio({
    required this.catalog,
    required this.initialSelection,
    required this.onPreview,
    required this.onTypography,
    super.key,
  });

  final AppearanceCatalog catalog;
  final AppearanceSelection initialSelection;
  final ValueChanged<AppearanceSelection> onPreview;
  final VoidCallback onTypography;

  @override
  State<AppearanceStudio> createState() => _AppearanceStudioState();
}

class _AppearanceStudioState extends State<AppearanceStudio> {
  late AppearanceSelection _draft = widget.initialSelection;
  late final List<AppearanceSelection> _history = [_draft];
  int _historyIndex = 0;
  final _search = TextEditingController();
  String _themeFamily = 'All families';
  String _styleFamily = 'All families';
  String _styleKind = 'All';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(AppearanceSelection next) {
    if (next.themeName == _draft.themeName &&
        next.styleName == _draft.styleName &&
        mapEquals(next.overrides, _draft.overrides)) return;
    setState(() {
      _draft = next;
      if (_historyIndex < _history.length - 1) {
        _history.removeRange(_historyIndex + 1, _history.length);
      }
      _history.add(next);
      if (_history.length > 60) _history.removeAt(0);
      _historyIndex = _history.length - 1;
    });
    widget.onPreview(next);
  }

  void _undo() {
    if (_historyIndex == 0) return;
    setState(() {
      _historyIndex--;
      _draft = _history[_historyIndex];
    });
    widget.onPreview(_draft);
  }

  void _redo() {
    if (_historyIndex >= _history.length - 1) return;
    setState(() {
      _historyIndex++;
      _draft = _history[_historyIndex];
    });
    widget.onPreview(_draft);
  }

  List<ThemeDefinition> get _filteredThemes {
    final query = _search.text.trim().toLowerCase();
    return widget.catalog.themes.where((theme) {
      final matchesQuery = query.isEmpty ||
          theme.name.toLowerCase().contains(query) ||
          theme.family.toLowerCase().contains(query);
      return matchesQuery &&
          (_themeFamily == 'All families' || theme.family == _themeFamily);
    }).toList(growable: false);
  }

  List<StyleDefinition> get _filteredStyles {
    final query = _search.text.trim().toLowerCase();
    return widget.catalog.styles.where((style) {
      final matchesQuery = query.isEmpty ||
          style.name.toLowerCase().contains(query) ||
          style.family.toLowerCase().contains(query) ||
          style.description.toLowerCase().contains(query) ||
          style.aestheticGroup.toLowerCase().contains(query) ||
          style.layout.classFlags.any((flag) => flag.contains(query));
      final matchesKind = _styleKind == 'All' ||
          (_styleKind == 'Structural' && !style.isExpressive) ||
          (_styleKind == 'Expressive' && style.isExpressive);
      final family = style.isExpressive ? style.aestheticGroup : style.family;
      return matchesQuery && matchesKind &&
          (_styleFamily == 'All families' || family == _styleFamily);
    }).toList(growable: false);
  }

  List<String> get _themeFamilies => [
        'All families',
        ...widget.catalog.themes.map((item) => item.family).toSet().toList()..sort(),
      ];

  List<String> get _styleFamilies => [
        'All families',
        ...widget.catalog.styles
            .map((item) => item.isExpressive ? item.aestheticGroup : item.family)
            .toSet()
            .toList()
          ..sort(),
      ];

  @override
  Widget build(BuildContext context) {
    final appearance = AppearanceEngine.resolve(widget.catalog, _draft);
    final accent = appearance.color('--color-accent');
    final muted = appearance.color('--text-secondary');
    return DefaultTabController(
      length: 2,
      child: Dialog.fullscreen(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Appearance Studio',
                              style: Theme.of(context).textTheme.titleLarge),
                          Text('100 colour themes · 162 interface styles',
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Undo appearance change',
                      onPressed: _historyIndex > 0 ? _undo : null,
                      icon: const Icon(Icons.undo),
                    ),
                    IconButton(
                      tooltip: 'Redo appearance change',
                      onPressed: _historyIndex < _history.length - 1 ? _redo : null,
                      icon: const Icon(Icons.redo),
                    ),
                    IconButton(
                      tooltip: 'Typography and fonts',
                      onPressed: widget.onTypography,
                      icon: const Icon(Icons.text_fields),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    AppearanceSurface(
                      backgroundKey: '--bg-editor',
                      radius: appearance.isBrutalist ? 0 : 12,
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _SelectionPill(label: 'THEME', value: _draft.themeName, color: accent),
                          _SelectionPill(
                            label: 'STYLE',
                            value: _draft.styleName,
                            color: accent,
                            subtitle: appearance.style.isExpressive
                                ? 'Own palette'
                                : 'Inherits selected theme',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    TabBar(
                      labelColor: accent,
                      unselectedLabelColor: muted,
                      indicatorColor: accent,
                      tabs: const [
                        Tab(text: 'Colour themes · 100'),
                        Tab(text: 'Interface styles · 162'),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildThemeBrowser(accent),
                    _buildStyleBrowser(accent),
                  ],
                ),
              ),
              Divider(height: 1, color: appearance.color('--divider-color')),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Live preview · changes are saved only when you press Apply.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: muted),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 6),
                    FilledButton(
                      key: const ValueKey('appearance-apply-button'),
                      onPressed: () => Navigator.of(context).pop(_draft),
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThemeBrowser(Color accent) {
    final themes = _filteredThemes;
    return Column(
      children: [
        _filters(
          count: '${themes.length} of 100 themes',
          families: _themeFamilies,
          value: _themeFamily,
          onFamily: (value) => setState(() => _themeFamily = value),
          hint: 'Search themes or colour families…',
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 820 ? 3 : 2;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: columns == 3 ? 1.48 : 1.34,
                ),
                itemCount: themes.length,
                itemBuilder: (context, index) {
                  final theme = themes[index];
                  return _ThemeCard(
                    theme: theme,
                    selected: theme.name == _draft.themeName,
                    accent: accent,
                    onTap: () => _select(_draft.copyWith(themeName: theme.name)),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildStyleBrowser(Color accent) {
    final styles = _filteredStyles;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 6,
              children: [
                _kindChip('All', AppearanceCatalog.expectedStyleCount, accent),
                _kindChip('Structural', AppearanceCatalog.expectedStructuralStyleCount, accent),
                _kindChip('Expressive', AppearanceCatalog.expectedExpressiveStyleCount, accent),
              ],
            ),
          ),
        ),
        _filters(
          count: '${styles.length} of 162 styles',
          families: _styleFamilies,
          value: _styleFamily,
          onFamily: (value) => setState(() => _styleFamily = value),
          hint: 'Search styles, layouts or visual languages…',
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 820 ? 3 : 2;
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: columns == 3 ? 1.2 : 1.02,
                ),
                itemCount: styles.length,
                itemBuilder: (context, index) {
                  final style = styles[index];
                  return _StyleCard(
                    style: style,
                    theme: widget.catalog.themeNamed(_draft.themeName),
                    selected: style.name == _draft.styleName,
                    accent: accent,
                    onTap: () => _select(_draft.copyWith(styleName: style.name)),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _kindChip(String value, int count, Color accent) => ChoiceChip(
        label: Text('$value  $count'),
        selected: _styleKind == value,
        selectedColor: accent.withValues(alpha: .18),
        onSelected: (_) => setState(() {
          _styleKind = value;
          _styleFamily = 'All families';
        }),
      );

  Widget _filters({
    required String count,
    required List<String> families,
    required String value,
    required ValueChanged<String> onFamily,
    required String hint,
  }) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Column(
          children: [
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: hint,
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: families.contains(value) ? value : 'All families',
                    isExpanded: true,
                    isDense: true,
                    decoration: const InputDecoration(
                      labelText: 'Family / aesthetic',
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    ),
                    items: families.map((family) => DropdownMenuItem(
                      value: family,
                      child: Text(family, overflow: TextOverflow.ellipsis),
                    )).toList(),
                    onChanged: (next) => onFamily(next ?? 'All families'),
                  ),
                ),
                const SizedBox(width: 10),
                Text(count, style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ],
        ),
      );
}

class _SelectionPill extends StatelessWidget {
  const _SelectionPill({required this.label, required this.value, required this.color, this.subtitle});
  final String label, value;
  final Color color;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(5)),
        child: Text(label, style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: .7)),
      ),
      const SizedBox(width: 6),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: Theme.of(context).textTheme.labelLarge),
        if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.labelSmall),
      ]),
    ],
  );
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.theme, required this.selected, required this.accent, required this.onTap});
  final ThemeDefinition theme;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = theme.tokens;
    final surface = parseAppearanceColor(t['--bg-editor'] ?? '#202020');
    final names = ['--bg-window', '--bg-editor', '--color-accent', '--text-primary', '--bg-button'];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? accent : parseAppearanceColor(t['--border-color'] ?? '#555555'),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(child: Text(theme.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: parseAppearanceColor(t['--text-primary'] ?? '#fff'), fontWeight: FontWeight.w700))),
                if (selected) Icon(Icons.check_circle, size: 17, color: accent),
              ]),
              const SizedBox(height: 3),
              Text(theme.family, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: parseAppearanceColor(t['--text-secondary'] ?? '#aaa'), fontSize: 10)),
              const Spacer(),
              Row(children: [
                for (final key in names)
                  Expanded(child: Container(
                    height: 22,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      color: parseAppearanceColor(t[key] ?? 'transparent', fallback: Colors.transparent),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: parseAppearanceColor(t['--border-color'] ?? '#555').withValues(alpha: .7)),
                    ),
                  )),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _StyleCard extends StatelessWidget {
  const _StyleCard({required this.style, required this.theme, required this.selected, required this.accent, required this.onTap});
  final StyleDefinition style;
  final ThemeDefinition theme;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = style.isExpressive ? style.paletteTokens : theme.tokens;
    final l = style.layout;
    final background = parseAppearanceColor(palette['--bg-window'] ?? '#202020');
    final panel = parseAppearanceColor(palette['--bg-toolbar'] ?? palette['--bg-editor'] ?? '#292929');
    final foreground = parseAppearanceColor(palette['--text-primary'] ?? '#fff');
    final highlight = parseAppearanceColor(palette['--color-accent'] ?? '#888');
    final edge = parseAppearanceColor(palette['--border-color'] ?? '#555');
    final rawRadius = style.tokens['--tab-radius'] ?? style.tokens['--radius-md'] ?? '6px';
    final radiusMatch = RegExp(r'\d+(?:\.\d+)?').firstMatch(rawRadius);
    final radius = (l.hasFlag('hardline') || l.hasFlag('neo-brutalist') || l.hasFlag('brutalist-mono'))
        ? 0.0 : (double.tryParse(radiusMatch?.group(0) ?? '6') ?? 6).clamp(0, 20).toDouble();
    final hard = l.hasFlag('hardline') || l.hasFlag('neo-brutalist') || l.hasFlag('brutalist-mono');
    final sideRail = l.showSidebar || l.pinnedRail || l.tabPlacement == 'left' || l.tabMode == 'vertical';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(hard ? 0 : 12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(hard ? 0 : 12),
            border: Border.all(color: selected ? accent : edge, width: selected ? 2 : (hard ? 2 : 1)),
            boxShadow: l.hasFlag('neo-brutalist') || l.hasFlag('cut-paper')
                ? [BoxShadow(color: foreground.withValues(alpha: .34), offset: const Offset(3, 3), blurRadius: 0)]
                : l.hasFlag('neon-glow') || l.hasFlag('vaporwave-grid')
                    ? [BoxShadow(color: highlight.withValues(alpha: .35), blurRadius: 10)]
                    : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(style.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: foreground, fontWeight: FontWeight.w700, fontSize: 12))),
              if (selected) Icon(Icons.check_circle, size: 16, color: accent),
            ]),
            const SizedBox(height: 2),
            Text(style.isExpressive ? style.aestheticGroup : style.family, maxLines: 1,
              overflow: TextOverflow.ellipsis, style: TextStyle(color: foreground.withValues(alpha: .7), fontSize: 9)),
            const SizedBox(height: 8),
            Expanded(child: AppearanceStyleMiniature(
              style: style, background: panel, foreground: foreground,
              accent: highlight, edge: edge, radius: radius)),
            const SizedBox(height: 6),
            Row(children: [
              _StyleKindBadge(label: style.isExpressive ? 'EXPRESSIVE' : 'STRUCTURAL', color: highlight),
              const Spacer(),
              Text(style.isExpressive ? 'Own palette' : 'Uses selected theme',
                style: TextStyle(color: foreground.withValues(alpha: .65), fontSize: 9)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class AppearanceStyleMiniature extends StatelessWidget {
  const AppearanceStyleMiniature({
    required this.style, required this.background, required this.foreground,
    required this.accent, required this.edge, required this.radius,
  });
  final StyleDefinition style;
  final Color background, foreground, accent, edge;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final l = style.layout;
    final hard = l.hasFlag('hardline') || l.hasFlag('neo-brutalist') || l.hasFlag('brutalist-mono');
    final tabs = Container(
      height: 9,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: .78),
        borderRadius: BorderRadius.circular(l.hasFlag('pill-tabs') ? 999 : radius),
      ),
    );
    final content = Expanded(child: Container(
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: edge, width: hard ? 1.5 : .6),
      ),
      padding: const EdgeInsets.all(5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Container(height: 4, width: double.infinity, color: foreground.withValues(alpha: .45)),
          Container(height: 4, width: double.infinity, color: foreground.withValues(alpha: .25)),
          Container(height: 4, width: l.centeredEditor ? 45 : double.infinity, color: foreground.withValues(alpha: .22)),
        ]),
    ));
    final main = Column(children: [
      Row(children: [Expanded(child: tabs), const SizedBox(width: 3), Expanded(child: Container(height: 5, color: foreground.withValues(alpha: .18)))]),
      const SizedBox(height: 5),
      content,
      if (l.showStatusBar) ...[
        const SizedBox(height: 4),
        Container(height: 3, color: foreground.withValues(alpha: .28)),
      ],
    ]);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: background,
        border: Border.all(color: edge, width: hard ? 1.5 : .6),
        borderRadius: BorderRadius.circular(radius),
        gradient: l.hasFlag('skeuomorphic') || l.hasFlag('y2k-chrome')
            ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [background, background.withValues(alpha: .72)])
            : null,
      ),
      child: Row(children: [
        if (l.pinnedRail || l.showSidebar || l.tabPlacement == 'left' || l.tabMode == 'vertical')
          Container(width: 13, margin: const EdgeInsets.only(right: 4), color: foreground.withValues(alpha: .15)),
        Expanded(child: main),
        if (l.dualView) ...[
          const SizedBox(width: 4),
          Expanded(child: Container(
            decoration: BoxDecoration(color: foreground.withValues(alpha: .05), border: Border.all(color: edge)),
            child: Column(children: [
              Container(height: 7, color: accent.withValues(alpha: .5)),
              Expanded(child: Center(child: Icon(Icons.view_column, size: 14, color: foreground))),
            ]),
          )),
        ],
      ]),
    );
  }
}

class _StyleKindBadge extends StatelessWidget {
  const _StyleKindBadge({required this.label, required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .18), borderRadius: BorderRadius.circular(4)),
    child: Text(label, style: TextStyle(color: color, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: .5)),
  );
}
