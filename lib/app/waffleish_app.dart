import 'package:material_ui/material_ui.dart';

import '../features/editor/editor_screen.dart';

class WaffleishApp extends StatelessWidget {
  const WaffleishApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFFB7A4FF);
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
      surface: const Color(0xFF15151B),
    );

    return MaterialApp(
      title: 'Waffleish',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF101015),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF101015),
          foregroundColor: Color(0xFFF1EFF8),
          elevation: 0,
          centerTitle: false,
        ),
        dividerColor: const Color(0xFF2A2932),
        textSelectionTheme: const TextSelectionThemeData(
          cursorColor: seed,
          selectionColor: Color(0x665F4DA8),
          selectionHandleColor: seed,
        ),
      ),
      home: const EditorScreen(),
    );
  }
}
