import 'dart:io';

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:material_ui/material_ui.dart' show Text, TextField;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/app/waffleish_app.dart';
import 'package:waffleish/core/appearance_catalog.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDirectory;
  late AppearanceCatalog testCatalog;

  setUpAll(() async {
    testCatalog = await AppearanceCatalog.load();
  });

  setUp(() async {
    supportDirectory = await Directory.systemTemp.createTemp('waffleish-test-');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, (call) async {
      if (call.method == 'getApplicationSupportDirectory') {
        return supportDirectory.path;
      }
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);

    if (await supportDirectory.exists()) {
      await supportDirectory.delete(recursive: true);
    }
  });

  Future<void> pumpReadyEditor(
    WidgetTester tester, {
    bool exerciseBundledStartup = false,
  }) async {
    await tester.pumpWidget(
      exerciseBundledStartup
          ? const WaffleishApp()
          : WaffleishApp(catalog: testCatalog),
    );

    // The production-startup test has to wait for the async asset bundle and
    // session restore. Editor behaviour tests use the same validated,
    // immutable catalogue loaded once in setUpAll, so they stay focused on
    // editing rather than repeating asset I/O.
    for (var attempt = 0;
        attempt < 40 && find.text('waffleish').evaluate().isEmpty;
        attempt++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump(const Duration(milliseconds: 16));
    }

    final visibleTexts = tester
        .widgetList<Text>(find.byType(Text))
        .map((widget) => widget.data ?? widget.textSpan?.toPlainText() ?? '')
        .where((value) => value.isNotEmpty)
        .join(' | ');
    expect(
      find.text('waffleish'),
      findsOneWidget,
      reason: 'Editor did not finish startup. Rendered text: $visibleTexts',
    );
    expect(find.text('Start writing…'), findsOneWidget);
  }

  testWidgets('renders the Waffleish editor after session restore', (tester) async {
    await pumpReadyEditor(tester, exerciseBundledStartup: true);
  });

  Future<void> sendControlShortcut(
    WidgetTester tester,
    LogicalKeyboardKey key,
  ) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(key);
    await tester.sendKeyUpEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(milliseconds: 350));
  }

  testWidgets('undo and redo restore the active document text', (tester) async {
    await pumpReadyEditor(tester);

    final editorFinder = find.byKey(const ValueKey('editor-text-field'));
    await tester.tap(editorFinder);
    await tester.enterText(editorFinder, 'hello world');
    await tester.pump();

    final controller = tester.widget<TextField>(editorFinder).controller!;
    expect(controller.text, 'hello world');

    await sendControlShortcut(tester, LogicalKeyboardKey.keyZ);
    expect(controller.text, '');

    await sendControlShortcut(tester, LogicalKeyboardKey.keyY);
    expect(controller.text, 'hello world');
  });

  testWidgets('find and replace all is one undoable editing operation', (tester) async {
    await pumpReadyEditor(tester);

    final editorFinder = find.byKey(const ValueKey('editor-text-field'));
    await tester.tap(editorFinder);
    await tester.enterText(editorFinder, 'hello hello');
    await tester.pump();
    final controller = tester.widget<TextField>(editorFinder).controller!;

    await sendControlShortcut(tester, LogicalKeyboardKey.keyH);
    expect(find.text('Find & Replace'), findsOneWidget);

    final queryField = find.byKey(const ValueKey('find-query-field'));
    final replacementField = find.byKey(const ValueKey('replace-value-field'));
    expect(queryField, findsOneWidget);
    expect(replacementField, findsOneWidget);

    await tester.enterText(queryField, 'hello');
    await tester.enterText(replacementField, 'bye');
    await tester.pump();
    await tester.tap(find.text('Replace all'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.text, 'bye bye');

    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 350));
    await sendControlShortcut(tester, LogicalKeyboardKey.keyZ);
    expect(controller.text, 'hello hello');
  });
}
