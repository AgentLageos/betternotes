import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/features/editor/components/page_widget.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/text_box_model.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/models/tools/text_tool.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:frognotes/features/settings/providers/settings_notifier.dart';
import 'package:path/path.dart' as p;

/// Text boxes: the model and its storage, and the text tool on a page.

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

/// Tools: 0 text, 1 eraser, 2 selection.
class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup(tools: [TextTool(fontSize: 12), EraserTool(width: 3), SelectionTool()], toolIndex: 0, selectionMode: false)];

  void select(int index) => state = [state[0].copyWith(toolIndex: index)];
}

void main() {
  group('model', () {
    test('a page keeps its text boxes through encoding: text, place, size, rotation, colour', () async {
      final texts = [
        TextBoxModel(position: const Offset(12.5, 30), width: 80, text: 'Hello\nwörld ✓ 漢字', fontSize: 4.2, color: Colors.blue),
        TextBoxModel(position: const Offset(50, 100), width: 40, text: '', fontSize: 6, color: const Color(0x80FF0000), rotation: 0.5),
      ];
      final page = PageModel(pageWidth: 210, pageHeight: 297, texts: texts);
      final decoded = PageModel.decodeWithoutImages((await page.encode()).bytes).page;
      expect(decoded.texts, hasLength(2));
      for (var i = 0; i < 2; i++) {
        final (a, b) = (texts[i], decoded.texts[i]);
        expect((b.textID, b.position, b.width, b.text, b.fontSize, b.color.toARGB32(), b.rotation),
            (a.textID, a.position, a.width, a.text, a.fontSize, a.color.toARGB32(), a.rotation));
      }
    });

    test('pages stored before text boxes existed decode without texts', () async {
      final bytes = (await PageModel(pageWidth: 210, pageHeight: 297).encode()).bytes;
      final old = Uint8List.sublistView(bytes, 0, bytes.length - 4);     //without the text count
      expect(PageModel.decodeWithoutImages(old).page.texts, isEmpty);
    });

    test('geometry: the box is as wide as set, as high as its lines, rotated about its corner', () {
      final box = TextBoxModel(position: const Offset(10, 10), width: 30, text: 'a', fontSize: 4, color: Colors.black);
      expect(box.size.width, 30);
      expect(box.size.height, closeTo(4 * TextBoxModel.lineHeight, 0.01));
      expect(box.contains(const Offset(39, 14)), isTrue);
      expect(box.contains(const Offset(41, 14)), isFalse);
      expect(box.contains(const Offset(41, 14), slop: 1.5), isTrue);

      final turned = box.copyWith(rotation: 3.141592653589793 / 2);       //pointing down
      expect(turned.corners[1].dx, closeTo(10, 1e-9));
      expect(turned.corners[1].dy, closeTo(40, 1e-9));
      expect(turned.contains(const Offset(8, 35)), isTrue);
      expect(turned.contains(const Offset(35, 12)), isFalse);
    });

    test('toolbars saved before the text tool get it once, before the laser', () {
      final saved = [PenTool(), EraserTool(), LaserTool()];
      expect(EditorSetupNotifier.withTextTool(saved, offered: false).map((t) => t.type), ['PenTool', 'EraserTool', 'TextTool', 'LaserTool']);
      expect(EditorSetupNotifier.withTextTool(saved, offered: true), same(saved), reason: 'removed by the user');
    });

    testWidgets('text layout: within the frame budget, the rest over the next frames', (tester) async {
      TextLayouts.budget = 1e-9;      //one box per frame
      addTearDown(() => TextLayouts.budget = 2);
      final boxes = [for (var i = 0; i < 3; i++) TextBoxModel(position: Offset.zero, width: 50, text: 'box $i', fontSize: 4, color: Colors.black)];
      var notified = 0;
      void listener() => notified++;
      TextLayouts.instance.addListener(listener);
      addTearDown(() => TextLayouts.instance.removeListener(listener));

      expect([for (final b in boxes) TextLayouts.instance.ready(b)], [true, false, false]);
      await tester.pump();
      expect(notified, 1, reason: 'the painters repaint in the next frame');
      expect([for (final b in boxes) TextLayouts.instance.ready(b)], [true, true, false]);
      await tester.pump();
      expect([for (final b in boxes) TextLayouts.instance.ready(b)], [true, true, true]);
    });

    test('the text tool keeps its font size in the settings', () {
      final restored = TextTool.fromJson(TextTool(fontSize: 18).toJson());
      expect(restored.fontSize, 18);
      expect(TextTool.fromJson({'type': 'TextTool'}).fontSize, 12);
    });
  });

  group('text tool', () {
    late Directory dir;
    late ProviderContainer container;
    late int docID;
    late PageModel page;
    late Offset origin;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('text_tool_test');
      container = ProviderContainer(overrides: [
        platformProvider.overrideWith(() => PlatformSettingsNotifier(dir.path, dir.path)),
        settingsProvider.overrideWith(_TestSettings.new),
        editorSetupProvider.overrideWith(_TestEditorSetup.new),
      ]);
      container.read(meshRendererEnabledProvider.notifier).set(false); //no Rust library in tests
    });

    tearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });

    List<TextBoxModel> texts() => container.read(documentProvider(docID)).loadedPage(page.pageID)!.texts;
    void select(int tool) => (container.read(editorSetupProvider.notifier) as _TestEditorSetup).select(tool);

    /// Lets the document change (and its save) finish.
    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    Future<PageWidgetState> showPage(WidgetTester tester, [List<TextBoxModel> texts = const []]) async {
      page = PageModel(pageWidth: 210, pageHeight: 297, texts: texts);
      final path = p.join(dir.path, 'doc.bnf');
      await tester.runAsync(() async {
        await (await createDocumentFile(path, DocumentModel(
          pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [page.pageHeight],
        ))).close();
        docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
        await container.read(documentProvider(docID).notifier).loadWindowPages();
      });
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID))),
      ));
      await tester.pump();
      origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);
      return tester.state<PageWidgetState>(find.byType(PageWidget));
    }

    Future<void> tap(WidgetTester tester, Offset at, {PointerDeviceKind kind = PointerDeviceKind.touch}) async {
      final gesture = await tester.startGesture(origin + at, kind: kind);
      await gesture.up();
      await settle(tester);
    }

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
    }

    testWidgets('tap, type, tap outside: one text box, one undo step; a tap on it edits it', (tester) async {
      await showPage(tester);
      await tap(tester, const Offset(30, 40));
      expect(find.byType(TextField), findsOneWidget, reason: 'a tap opens a new text box');
      expect(tester.widget<EditableText>(find.byType(EditableText)).style, TextBoxModel.style(TextBoxModel.pointsToMm(12), Colors.black),
          reason: "the field draws like the page: nothing from the theme (its letter spacing was 0.5 mm at page scale)");
      await tester.enterText(find.byType(TextField), 'Hello');
      await tester.pump();
      expect(texts(), isEmpty, reason: 'nothing in the document while typing');

      await tap(tester, const Offset(100, 250));
      expect(find.byType(TextField), findsNothing, reason: 'the tap outside only closes the box');
      final text = texts().single;
      expect(text.text, 'Hello');
      expect(text.color.toARGB32(), Colors.black.toARGB32(), reason: "the toolbar's colour");
      expect(text.fontSize, closeTo(TextBoxModel.pointsToMm(12), 1e-9));
      expect(text.position.dx, 30);
      expect(text.contains(const Offset(30, 40)), isTrue, reason: 'the tap lies on the first line');
      expect(text.width, 210 - 10 - 30, reason: 'to 10 mm before the right edge');

      // A tap on the text opens it; another tool closes it.
      await tap(tester, const Offset(32, 40), kind: PointerDeviceKind.stylus);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Hello');
      await tester.enterText(find.byType(TextField), 'Hello world');
      // a colour picked while typing applies to the box
      container.read(editorSetupProvider.notifier).state = [container.read(editorSetupProvider)[0].copyWith(colorIndex: 2)];
      await tester.pump();
      expect(tester.widget<EditableText>(find.byType(EditableText)).style.color, container.read(editorSetupProvider)[0].colors[2]);
      select(1);
      await tester.pump();
      await settle(tester);
      expect(find.byType(TextField), findsNothing);
      expect(texts().single.text, 'Hello world');
      expect(texts().single.textID, text.textID);
      expect(texts().single.color.toARGB32(), container.read(editorSetupProvider)[0].colors[2].toARGB32());

      final notifier = container.read(documentProvider(docID).notifier);
      await tester.runAsync(notifier.undo);
      expect(texts().single.text, 'Hello');
      await tester.runAsync(notifier.undo);
      expect(texts(), isEmpty);
      await tester.runAsync(notifier.redo);
      await tester.runAsync(notifier.redo);
      expect(texts().single.text, 'Hello world');

      // Emptied: the box goes.
      select(0);
      await tester.pump();
      await tap(tester, const Offset(32, 40));
      await tester.enterText(find.byType(TextField), '  ');
      await tap(tester, const Offset(100, 250));
      expect(texts(), isEmpty);

      // A tap without typing leaves nothing.
      await tap(tester, const Offset(100, 250));
      expect(find.byType(TextField), findsOneWidget);
      await tap(tester, const Offset(150, 280));
      expect(texts(), isEmpty);
      await close(tester);
    });

    testWidgets('zoomed page: the field is laid out at screen size and sits exactly on the box', (tester) async {
      final box = TextBoxModel(position: const Offset(40, 40), width: 60, text: 'zoomed', fontSize: 5, color: Colors.black);
      page = PageModel(pageWidth: 210, pageHeight: 297, texts: [box]);
      final path = p.join(dir.path, 'doc.bnf');
      await tester.runAsync(() async {
        await (await createDocumentFile(path, DocumentModel(
          pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [page.pageHeight],
        ))).close();
        docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
        await container.read(documentProvider(docID).notifier).loadWindowPages();
      });
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Material(child: Align(alignment: Alignment.topLeft, child: Transform.scale(
          scale: 2,
          alignment: Alignment.topLeft,
          child: SizedBox(width: 210, height: 297, child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID)),
        )))),
      ));
      await tester.pump();
      final pageOrigin = tester.getTopLeft(find.byType(PageWidget));
      final gesture = await tester.startGesture(pageOrigin + const Offset(45, 42) * 2, kind: PointerDeviceKind.stylus);
      await gesture.up();
      await settle(tester);

      final editable = tester.widget<EditableText>(find.byType(EditableText));
      expect(editable.style.fontSize, 10, reason: '5 mm at 2 px per mm');
      expect(editable.controller.text, 'zoomed');
      final text = tester.renderObject<RenderBox>(find.byType(EditableText));
      final topLeft = text.localToGlobal(Offset.zero);
      expect(topLeft.dx, closeTo(pageOrigin.dx + 40 * 2, 0.01));
      expect(topLeft.dy, closeTo(pageOrigin.dy + 40 * 2, 0.01));
      expect(text.getTransformTo(null).getMaxScaleOnAxis(), closeTo(1, 1e-9), reason: 'not zoomed: handles and menu at normal size');
      await close(tester);
    });

    testWidgets('the eraser removes a text box it touches, undo brings it back', (tester) async {
      final box = TextBoxModel(position: const Offset(40, 40), width: 60, text: 'erase me', fontSize: 5, color: Colors.black);
      final state = await showPage(tester, [box]);
      select(1);
      await tester.pump();
      final drag = await tester.startGesture(origin + const Offset(70, 30), kind: PointerDeviceKind.stylus);
      for (var y = 30.0; y <= 50; y += 2) {
        await drag.moveTo(origin + Offset(70, y));
      }
      await tester.pump();
      expect(state.erasedTexts.single.textID, box.textID, reason: 'hidden while erasing');
      await drag.up();
      await settle(tester);
      expect(texts(), isEmpty);
      await tester.runAsync(container.read(documentProvider(docID).notifier).undo);
      expect(texts().single.textID, box.textID);
      await close(tester);
    });

    testWidgets('a lasso selects text boxes; moving them moves the box', (tester) async {
      final box = TextBoxModel(position: const Offset(50, 50), width: 30, text: 'move me', fontSize: 4, color: Colors.black);
      final state = await showPage(tester, [box]);
      select(2);
      await tester.pump();
      final lasso = await tester.startGesture(origin + const Offset(40, 40), kind: PointerDeviceKind.stylus);
      for (final pos in const [Offset(40, 40), Offset(90, 40), Offset(90, 70), Offset(40, 70), Offset(40, 41)]) {
        await lasso.moveTo(origin + pos);
      }
      await lasso.up();
      await tester.pump();
      expect(state.selectionActive, isTrue);
      expect(state.activeTexts.single.textID, box.textID);

      final drag = await tester.startGesture(origin + const Offset(58, 52.5), kind: PointerDeviceKind.stylus);
      await tester.pump();
      for (var i = 1; i <= 10; i++) {
        await drag.moveTo(origin + Offset(58 + 2.0 * i, 52.5 + 1.0 * i));
      }
      expect(state.activeTexts.single.position, box.position, reason: 'moved by the matrix while dragging');
      await drag.up();
      await tester.pump();
      expect(state.activeTexts.single.position.dx, closeTo(70, 1e-9));
      expect(state.activeTexts.single.position.dy, closeTo(60, 1e-9));

      await tap(tester, const Offset(150, 250), kind: PointerDeviceKind.stylus);      //ends the selection
      expect(state.selectionActive, isFalse);
      final moved = texts().single;
      expect(moved.textID, box.textID);
      expect(moved.position.dx, closeTo(70, 1e-9));
      expect(moved.text, 'move me');
      await close(tester);
    });
  });
}
