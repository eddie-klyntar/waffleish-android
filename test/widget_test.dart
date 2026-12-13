import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show ValueKey;
import 'package:material_ui/material_ui.dart' show Slider, TextField;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waffleish/app/waffleish_app.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

void main() {
  late Directory supportDirectory;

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

  Future<void> pumpReadyEditor(WidgetTester tester) async {
    await tester.pumpWidget(const WaffleishApp());
    for (var attempt = 0;
        attempt < 20 && find.text('waffleish').evaluate().isEmpty;
        attempt++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
    }
    expect(find.text('waffleish'), findsOneWidget);
    expect(find.text('Start writing…'), findsOneWidget);
  }

  testWidgets('renders the Waffleish editor after session restore', (tester) async {
    await pumpReadyEditor(tester);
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

  testWidgets('Typography Studio previews and cancels uncommitted changes', (tester) async {
    await pumpReadyEditor(tester);

    final editor = find.byKey(const ValueKey('editor-text-field'));
    final initialStyle = tester.widget<TextField>(editor).style!;

    await tester.tap(find.byTooltip('Appearance Studio'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Typography Studio'), findsOneWidget);

    final sliders = find.byType(Slider);
    expect(sliders, findsNWidgets(5));
    await tester.drag(sliders.first, const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 400));

    final previewStyle = tester.widget<TextField>(editor).style!;
    expect(previewStyle.fontSize, isNot(initialStyle.fontSize));

    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));

    final revertedStyle = tester.widget<TextField>(editor).style!;
    expect(revertedStyle.fontSize, initialStyle.fontSize);
    expect(
      File('${supportDirectory.path}/appearance/typography.json').existsSync(),
      isFalse,
    );
  });

  testWidgets('Typography Studio persists changes only after Apply', (tester) async {
    await pumpReadyEditor(tester);

    final editor = find.byKey(const ValueKey('editor-text-field'));
    await tester.tap(find.byTooltip('Appearance Studio'));
    await tester.pump(const Duration(milliseconds: 400));

    final sliders = find.byType(Slider);
    await tester.drag(sliders.first, const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 400));
    final previewSize = tester.widget<TextField>(editor).style!.fontSize!;

    await tester.tap(find.text('Apply'));
    await tester.pump(const Duration(milliseconds: 400));

    final file = File('${supportDirectory.path}/appearance/typography.json');
    expect(await file.exists(), isTrue);
    final saved = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(saved['editorFontSize'], previewSize);
  });

}
