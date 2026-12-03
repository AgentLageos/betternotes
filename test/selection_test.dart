import 'dart:io';
import 'dart:ui' as ui;

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/features/editor/components/drawer_widget.dart';
import 'package:frognotes/features/editor/components/page_widget.dart';
import 'package:frognotes/features/editor/components/selection_drawer.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/image_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:frognotes/features/settings/providers/settings_notifier.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';

/// R10-03: moving a selection changes only a matrix while dragging (no page widget rebuild, the
/// strokes keep their meshes) and moves the points exactly at pen-up; selected images move live.

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup(tools: [SelectionTool(selectionColor: Colors.green, controlColor: Colors.orange)], toolIndex: 0, selectionMode: false)];
}

void main() {
  late Directory dir;
  late ProviderContainer container;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('selection_test');
    container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(dir.path, dir.path)),
      settingsProvider.overrideWith(_TestSettings.new),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
    ]);
    container.read(meshRendererEnabledProvider.notifier).set(false);      //no Rust library in tests
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  testWidgets('moving a selection: matrix while dragging, exact points at pen-up, images live', (tester) async {
    Stroke line(double y) => Stroke(color: Colors.black, width: -1, points: [
          for (var x = 40.0; x <= 80; x += 2) PointModel(pos: Offset(x, y), width: 0.5),
        ]);
    final inside = [line(40), line(50)];
    final outside = line(200);
    late ImageModel image;
    late int docID;
    late PageModel page;
    final path = p.join(dir.path, 'doc.bnf');
    await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint()..color = Colors.blue);
      final pixels = await recorder.endRecording().toImage(4, 4);
      final png = (await pixels.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      image = ImageModel(width: 10, height: 10, position: const Offset(60, 60), rotation: 0, encodedBytes: png);
      page = PageModel(pageWidth: 210, pageHeight: 297, strokes: [...inside, outside], images: [image]);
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
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    // Lasso around the two lines and the image.
    final lasso = await tester.startGesture(origin + const Offset(30, 30), kind: PointerDeviceKind.stylus);
    for (final pos in const [Offset(30, 30), Offset(90, 30), Offset(90, 80), Offset(30, 80), Offset(30, 31)]) {
      await lasso.moveTo(origin + pos);
    }
    await lasso.up();
    await tester.pump();
    expect(state.selectionActive, isTrue);
    expect({for (final s in state.activeStrokes) s.strokeID}, {inside[0].strokeID, inside[1].strokeID});
    expect(state.activeImages.single.imageID, image.imageID);
    // the selection tool's colours: area for the outline, controls for handles and menu
    expect(state.selectionStrokes.last.color, Colors.green);
    expect(tester.widget<SelectionDrawer>(find.byType(SelectionDrawer)).controlColor, Colors.orange);
    // the colour button shows the colour it applies (the current pen colour)
    final setup = container.read(editorSetupProvider)[0];
    final colorIcon = tester.widget<Icon>(find.byIcon(Icons.color_lens));
    expect(colorIcon.color, setup.colors[setup.colorIndex]);

    // Drag from inside the selection (away from the rotate handle near its top) by (+20, +10).
    final pageElement = tester.element(find.byType(PageWidget));
    final drag = await tester.startGesture(origin + const Offset(50, 62), kind: PointerDeviceKind.stylus);
    await tester.pump();
    expect(state.selectionOperation, 0, reason: 'moving');
    final strokesBefore = state.activeStrokes;
    for (var i = 1; i <= 10; i++) {
      await drag.moveTo(origin + Offset(50 + 2.0 * i, 62 + 1.0 * i));
      expect(pageElement.dirty, isFalse, reason: 'a selection move must not rebuild the page widget');
    }
    expect(identical(state.activeStrokes, strokesBefore), isTrue, reason: 'strokes unchanged while dragging');
    expect(state.activeImages.single.position, const Offset(80, 70), reason: 'the image moves live');
    final drawer = tester.widget<DrawerWidget>(find.byType(DrawerWidget));
    expect(drawer.erasedImages.map((i) => i.imageID), [image.imageID], reason: 'the page does not draw it meanwhile');

    await drag.up();
    await tester.pump();
    for (final (moved, original) in [(state.activeStrokes[0], inside[0]), (state.activeStrokes[1], inside[1])]) {
      expect(moved.strokeID, original.strokeID);
      for (var j = 0; j < original.points.length; j++) {
        expect(moved.points[j].pos.dx, closeTo(original.points[j].pos.dx + 20, 1e-9));
        expect(moved.points[j].pos.dy, closeTo(original.points[j].pos.dy + 10, 1e-9));
        expect(moved.points[j].width, original.points[j].width);
      }
    }

    // Tap outside: the move goes into the document.
    final tap = await tester.startGesture(origin + const Offset(150, 250), kind: PointerDeviceKind.stylus);
    await tap.up();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final stored = container.read(documentProvider(docID)).loadedPage(page.pageID)!;
    final first = stored.strokes.firstWhere((s) => s.strokeID == inside[0].strokeID);
    expect(first.points.first.pos.dx, closeTo(60, 1e-9));
    expect(first.points.first.pos.dy, closeTo(50, 1e-9));
    expect(stored.strokes.firstWhere((s) => s.strokeID == outside.strokeID).points.first.pos, const Offset(40, 200));
    expect(stored.images.single.position, const Offset(80, 70));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  test('selection tools keep their colours; defaults blue area, red controls', () {
    final tool = SelectionTool(selectionColor: Colors.green, controlColor: Colors.orange);
    final restored = SelectionTool.fromJson(tool.toJson());
    expect(restored.selectionColor.toARGB32(), Colors.green.toARGB32());
    expect(restored.controlColor.toARGB32(), Colors.orange.toARGB32());
    final old = SelectionTool().toJson()..remove('controlColor');        //settings from before
    expect(SelectionTool.fromJson(old).controlColor, Colors.red);
    expect(SelectionTool().selectionColor, Colors.blue);
  });

  testWidgets('a side handle scales along one axis only', (tester) async {
    final strokes = [
      for (final y in [40.0, 60.0])
        Stroke(color: Colors.black, width: -1, points: [for (var x = 40.0; x <= 80; x += 2) PointModel(pos: Offset(x, y), width: 0.5)]),
    ];
    final page = PageModel(pageWidth: 210, pageHeight: 297, strokes: strokes);
    final path = p.join(dir.path, 'doc.bnf');
    late int docID;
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
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    final lasso = await tester.startGesture(origin + const Offset(30, 30), kind: PointerDeviceKind.stylus);
    for (final pos in const [Offset(30, 30), Offset(90, 30), Offset(90, 70), Offset(30, 70), Offset(30, 31)]) {
      await lasso.moveTo(origin + pos);
    }
    await lasso.up();
    await tester.pump();
    expect(state.selectionActive, isTrue);

    // Right side handle: middle of the right edge. Dragged 10 mm to the right (and 5 mm down,
    // which must not matter).
    final outline = state.selectionStrokes.last.points.map((p) => p.pos).toList();
    final handle = (outline[3] + outline[2]) / 2;
    final center = Rect.fromPoints(outline[0], outline[2]).center;
    final drag = await tester.startGesture(origin + handle, kind: PointerDeviceKind.stylus);
    await tester.pump();
    expect(state.selectionOperation, 3, reason: 'side handle');
    for (var i = 1; i <= 5; i++) {
      await drag.moveTo(origin + handle + Offset(2.0 * i, 1.0 * i));
    }
    await drag.up();
    await tester.pump();

    final k = (handle.dx + 10 - center.dx) / (handle.dx - center.dx);
    for (var s = 0; s < 2; s++) {
      final original = strokes[s].points, scaled = state.activeStrokes[s].points;
      for (var j = 0; j < original.length; j++) {
        expect(scaled[j].pos.dx, closeTo(center.dx + (original[j].pos.dx - center.dx) * k, 1e-6));
        expect(scaled[j].pos.dy, closeTo(original[j].pos.dy, 1e-9), reason: 'height unchanged');
        expect(scaled[j].width, original[j].width);
      }
    }

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  testWidgets('the tool before the selection tool comes back when the selection ends', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final line = Stroke(color: Colors.black, width: -1, points: [
      for (var x = 40.0; x <= 80; x += 2) PointModel(pos: Offset(x, 50), width: 0.5),
    ]);
    final page = PageModel(pageWidth: 210, pageHeight: 297, strokes: [line]);
    final path = p.join(dir.path, 'doc.bnf');
    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page], created: DateTime(2026), author: 'a', title: 't',
        pageList: [page.pageID], pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    final setup = container.read(editorSetupProvider.notifier);
    setup.state = [EditorSetup(tools: [PenTool(), SelectionTool()], toolIndex: 0, selectionMode: false)];
    int tool() => container.read(editorSetupProvider)[0].toolIndex;
    List<Stroke> strokes() => container.read(documentProvider(docID)).loadedPage(page.pageID)!.strokes;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID))),
    ));
    await tester.pump();
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);
    Future<void> drag(List<Offset> positions) async {
      final g = await tester.startGesture(origin + positions.first, kind: PointerDeviceKind.stylus);
      for (final pos in positions.skip(1)) {
        await g.moveTo(origin + pos);
      }
      await tester.runAsync(() async {
        await g.up();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
    }

    // A lasso over nothing: the selection is over at once.
    await tester.runAsync(() => setup.setToolIndex(0, 1));
    await drag(const [Offset(120, 120), Offset(150, 120), Offset(150, 150), Offset(120, 150), Offset(120, 121)]);
    expect(state.selectionActive, isFalse);
    expect(tool(), 0);

    // A lasso around the line: the selection tool stays while the selection lives.
    await tester.runAsync(() => setup.setToolIndex(0, 1));
    await drag(const [Offset(30, 30), Offset(90, 30), Offset(90, 70), Offset(30, 70), Offset(30, 31)]);
    expect(state.selectionActive, isTrue);
    expect(tool(), 1);

    // A drag outside ends it: the pen comes back, and that drag draws nothing.
    await drag(const [Offset(150, 250), Offset(160, 255), Offset(170, 260)]);
    expect(state.selectionActive, isFalse);
    expect(tool(), 0);
    expect(strokes().map((s) => s.strokeID), [line.strokeID], reason: 'no ink from the touch that ended the selection');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });
}
