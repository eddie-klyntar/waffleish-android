import 'dart:io';

import 'package:material_ui/material_ui.dart' show Icons, TextField;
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

  Future<void> openOverflow(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Editor actions'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Undo'), findsOneWidget);
  }

  testWidgets('renders the Waffleish editor after session restore', (tester) async {
    await pumpReadyEditor(tester);
  });

  testWidgets('undo and redo restore the active document text', (tester) async {
    await pumpReadyEditor(tester);

    final editorFinder = find.byType(TextField).first;
    await tester.tap(editorFinder);
    await tester.enterText(editorFinder, 'hello world');
    await tester.pump();

    final controller = tester.widget<TextField>(editorFinder).controller!;
    expect(controller.text, 'hello world');

    await openOverflow(tester);
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(controller.text, '');

    await openOverflow(tester);
    expect(find.text('Redo'), findsOneWidget);
    await tester.tap(find.text('Redo').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(controller.text, 'hello world');
  });

  testWidgets('find and replace all is one undoable editing operation', (tester) async {
    await pumpReadyEditor(tester);

    final editorFinder = find.byType(TextField).first;
    await tester.tap(editorFinder);
    await tester.enterText(editorFinder, 'hello hello');
    await tester.pump();
    final controller = tester.widget<TextField>(editorFinder).controller!;

    await openOverflow(tester);
    await tester.tap(find.text('Find & Replace').first);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Replace all'), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'hello');
    await tester.enterText(fields.at(2), 'bye');
    await tester.pump();
    await tester.tap(find.text('Replace all'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(controller.text, 'bye bye');

    await tester.tap(find.text('Close'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await openOverflow(tester);
    await tester.tap(find.text('Undo').first);
    await tester.pump();
    expect(controller.text, 'hello hello');
  });
}
