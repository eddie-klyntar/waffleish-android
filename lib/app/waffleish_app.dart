import 'package:material_ui/material_ui.dart';
import '../core/appearance_catalog.dart';
import '../core/appearance_engine.dart';
import '../features/editor/editor_screen.dart';

class WaffleishApp extends StatefulWidget {
  const WaffleishApp({super.key, this.catalog});

  /// Optional preloaded catalogue for deterministic widget tests.
  /// Production launches omit this and load the bundled catalogue normally.
  final AppearanceCatalog? catalog;
  @override
  State<WaffleishApp> createState() => _WaffleishAppState();
}

class _WaffleishAppState extends State<WaffleishApp> {
  late final Future<AppearanceCatalog> _catalogFuture =
      widget.catalog == null
          ? AppearanceCatalog.load()
          : Future<AppearanceCatalog>.value(widget.catalog!);
  AppearanceSelection _selection = const AppearanceSelection();

  void _updateAppearance(AppearanceSelection value) {
    if (mounted) setState(() => _selection = value);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppearanceCatalog>(
    future: _catalogFuture,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return MaterialApp(
        title: 'Waffleish', debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.palette_outlined, size: 42),
            const SizedBox(height: 16),
            const Text('Appearance catalogue could not be loaded.'),
            const SizedBox(height: 8),
            Text('${snapshot.error}', textAlign: TextAlign.center),
          ]),
        ))));
      }
      final catalog = snapshot.data;
      if (catalog == null) {
        return MaterialApp(
        title: 'Waffleish', debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: const Scaffold(body: Center(child: CircularProgressIndicator())));
      }
      final resolved = AppearanceEngine.resolve(catalog, _selection);
      return AppearanceScope(
        appearance: resolved,
        child: MaterialApp(
          title: 'Waffleish', debugShowCheckedModeBanner: false,
          theme: resolved.toThemeData(),
          home: EditorScreen(catalog: catalog, appearance: _selection,
            onAppearanceChanged: _updateAppearance),
        ),
      );
    },
  );
}
