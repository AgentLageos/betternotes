import 'dart:io';

import 'package:betternotes/core/providers/global_providers.dart';
import 'package:betternotes/core/providers/platform_notifier.dart';
import 'package:betternotes/features/editor/components/drawer_widget.dart';
import 'package:betternotes/features/editor/components/page_widget.dart';
import 'package:betternotes/features/editor/data/document_file.dart';
import 'package:betternotes/features/editor/models/page/document_model.dart';
import 'package:betternotes/features/editor/models/page/editor_setup.dart';
import 'package:betternotes/features/editor/models/page/page_model.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/models/tools/pen_tool.dart';
import 'package:betternotes/features/editor/models/tools/shape_tool.dart';
import 'package:betternotes/features/editor/models/tools/line_tool.dart';
import 'package:betternotes/features/editor/rendering/mesh_page_renderer.dart';
import 'package:betternotes/features/settings/models/settings.dart';
import 'package:betternotes/features/settings/providers/settings_notifier.dart';
import 'package:betternotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:betternotes/src/rust/frb_generated.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderCustomPaint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// ROADMAP T-02: drawing through the mesh renderer doesn't change document data. Stylus events go
/// through a real [PageWidget] with the real Rust library; the strokes stored at pen-up (in memory,
/// after the page mesh is on screen, after undo/redo and after close/reopen) must equal what the
/// widget drew.
///
/// Needs the release build of the Rust library (`cargo build --release` in `rust/`), which
/// `RustLib.init` loads from `rust/target/release/`.

/// Settings without the config file (it would also reset the mesh renderer switch).
class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

/// Editor setup without the config file: pen, a rectangle shape tool, a marker.
class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup(tools: [PenTool(), ShapeTool(shape: ShapeShape.rect), PenTool(penType: PenType.marker), LineTool(line: LineType.sine, style: LineStyle.dashed), PenTool(penType: PenType.pencil)], toolIndex: 0)];

  void useTool(int index) => state = [state[0].copyWith(toolIndex: index)];

  /// No config file in tests (committing a curve remembers its values in the tool).
  @override
  Future<void> saveToJson() async {}
}

typedef _Points = List<(Offset, double)>;

_Points _points(Stroke s) => [for (final pt in s.points) (pt.pos, pt.width)];

void main() {
  late Directory dir;
  late ProviderContainer container;

  setUpAll(() async => RustLib.init());

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('mesh_pen_up_test');
    container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(dir.path, dir.path)),
      settingsProvider.overrideWith(_TestSettings.new),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
    ]);
    container.read(meshRendererEnabledProvider.notifier).set(true);
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  testWidgets('strokes drawn through the mesh renderer are stored unchanged', (tester) async {
    final path = p.join(dir.path, 'doc.bnf');
    final page = PageModel(pageWidth: 210, pageHeight: 297);
    final pageID = page.pageID;

    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page],
        created: DateTime(2026),
        author: 'a',
        title: 't',
        pageList: [pageID],
        pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    DocumentNotifier notifier() => container.read(documentProvider(docID).notifier);
    List<Stroke> stored() => container.read(documentProvider(docID)).loadedPage(pageID)!.strokes;

    expect(notifier().renderer, isA<MeshPageRenderer>());

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: pageID))),
    ));
    await tester.pump();

    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    // Top left of the page canvas: the stack centred in the PageWidget has the page's size.
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    /// Waits until the committed strokes are part of the page mesh (the widget stops drawing them
    /// as pending strokes then); the Rust worker needs real time.
    Future<void> waitForMesh() async {
      for (var i = 0; i < 200 && state.pendingStrokes.isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(state.pendingStrokes, isEmpty, reason: 'page mesh never arrived');
    }

    /// Draws [positions] (page coordinates) with the stylus; returns the active stroke as the widget
    /// had it right before pen-up.
    Future<Stroke> draw(List<Offset> positions) async {
      final gesture = await tester.startGesture(origin + positions.first, kind: PointerDeviceKind.stylus);
      for (final pos in positions.skip(1)) {
        await gesture.moveTo(origin + pos);
        await tester.pump();
      }
      final drawn = state.activeStrokes.single;
      final snapshot = drawn.copyWith(points: [...drawn.points]);
      await gesture.up();
      await tester.pump();
      await waitForMesh();
      return snapshot;
    }

    // Pen: a curve with irregular spacing, points well apart so the widget keeps all of them.
    final penInput = [for (var i = 0; i < 20; i++) Offset(30 + i * 4.5 + (i % 3) * 0.37, 60 + (i * i % 7) * 3.1)];
    final pen = await draw(penInput);
    // The widget's screen -> page conversion rounds in the last bits; everything after it is exact.
    expect(pen.points.length, penInput.length, reason: 'the widget dropped points');
    for (var i = 0; i < penInput.length; i++) {
      expect((pen.points[i].pos - penInput[i]).distance, lessThan(1e-9), reason: 'point $i');
      expect(pen.points[i].width, 0.4);
    }
    expect(stored().length, 1);
    expect(stored().single.kind, StrokeKind.freehand);
    expect(stored().single.color.toARGB32(), Colors.black.toARGB32());
    expect(_points(stored().single), _points(pen));

    // Shape: a rectangle (corner points computed by the widget).
    (container.read(editorSetupProvider.notifier) as _TestEditorSetup).useTool(1);
    await tester.pump();
    final rect = await draw([const Offset(40, 150), const Offset(70, 170), const Offset(120.5, 201.25)]);
    expect(stored().length, 2);
    expect(stored().last.kind, StrokeKind.shape);
    expect(_points(stored().last), _points(rect));
    expect(_points(stored().first), _points(pen), reason: 'the pen stroke changed after the shape was added');

    final expected = [_points(pen), _points(rect)];
    _Points? pointsOf(int i) => stored().length > i ? _points(stored()[i]) : null;

    // Undo removes the shape, redo brings it back unchanged.
    await tester.runAsync(() => notifier().undo());
    await tester.pump();
    expect(stored().length, 1);
    expect(pointsOf(0), expected[0]);
    await tester.runAsync(() => notifier().redo());
    await tester.pump();
    expect([pointsOf(0), pointsOf(1)], expected);

    // Close (saves) and reopen: the file holds the same points.
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await container.read(openDocumentsProvider.notifier).close(docID);
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    expect([pointsOf(0), pointsOf(1)], expected);
    expect([for (final s in stored()) s.kind], [StrokeKind.freehand, StrokeKind.shape]);
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  // ROADMAP R9-03: a pen move repaints only the live layer. The page widget is not rebuilt and the
  // page layer (all page meshes) is not repainted; the live layer is.
  for (final mesh in [true, false]) testWidgets('pen moves repaint only the live layer (${mesh ? 'mesh' : 'classic'} renderer)', (tester) async {
    container.read(meshRendererEnabledProvider.notifier).set(mesh);
    final path = p.join(dir.path, 'live.bnf');
    final page = PageModel(pageWidth: 210, pageHeight: 297);
    final pageID = page.pageID;

    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page],
        created: DateTime(2026),
        author: 'a',
        title: 't',
        pageList: [pageID],
        pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: pageID))),
    ));
    await tester.pump();

    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);
    Element pageWidget() => tester.element(find.byType(PageWidget));
    RenderCustomPaint layer<T>() => tester.renderObject<RenderCustomPaint>(
        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is T));

    final gesture = await tester.startGesture(origin + const Offset(30, 60), kind: PointerDeviceKind.stylus);
    await tester.pump();
    for (var i = 1; i <= 5; i++) {
      await gesture.moveTo(origin + Offset(30 + i * 5.0, 60 + i * 2.0));
      expect(pageWidget().dirty, isFalse, reason: 'move $i rebuilt the page widget');
      expect(layer<PagePainter>().debugNeedsPaint, isFalse, reason: 'move $i repaints the page layer');
      expect(layer<LivePainter>().debugNeedsPaint, isTrue, reason: 'move $i does not repaint the live layer');
      await tester.pump();
    }
    expect(state.activeStrokes.single.points.length, 6);

    await gesture.up();
    await tester.pump();
    for (var i = 0; i < 200 && state.pendingStrokes.isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(state.pendingStrokes, isEmpty, reason: 'page mesh never arrived');
    expect(container.read(documentProvider(docID)).loadedPage(pageID)!.strokes.single.points.length, 6);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  // ET-02: the marker draws marker strokes (selected width × factor) that are stored as markers
  // and survive close/reopen. While drawing, the page layer repaints (it draws markers under the
  // ink); the page widget is still not rebuilt.
  testWidgets('marker strokes are drawn under the ink and stored as markers', (tester) async {
    (container.read(editorSetupProvider.notifier) as _TestEditorSetup).useTool(2);
    final path = p.join(dir.path, 'marker.bnf');
    final page = PageModel(pageWidth: 210, pageHeight: 297);
    final pageID = page.pageID;

    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page],
        created: DateTime(2026),
        author: 'a',
        title: 't',
        pageList: [pageID],
        pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    List<Stroke> stored() => container.read(documentProvider(docID)).loadedPage(pageID)!.strokes;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: pageID))),
    ));
    await tester.pump();

    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);
    Element pageWidget() => tester.element(find.byType(PageWidget));
    RenderCustomPaint layer<T>() => tester.renderObject<RenderCustomPaint>(
        find.byWidgetPredicate((w) => w is CustomPaint && w.painter is T));

    final gesture = await tester.startGesture(origin + const Offset(30, 60), kind: PointerDeviceKind.stylus);
    await tester.pump();
    for (var i = 1; i <= 5; i++) {
      await gesture.moveTo(origin + Offset(30 + i * 5.0, 60 + i * 2.0));
      expect(pageWidget().dirty, isFalse, reason: 'move $i rebuilt the page widget');
      expect(layer<PagePainter>().debugNeedsPaint, isTrue, reason: 'move $i does not repaint the page layer');
      await tester.pump();
    }
    final drawn = state.activeStrokes.single;
    expect(drawn.ink, StrokeInk.marker);
    expect(drawn.points.every((pt) => pt.width == 0.4 * Stroke.markerWidthFactor), isTrue);

    await gesture.up();
    await tester.pump();
    for (var i = 0; i < 200 && state.pendingStrokes.isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(state.pendingStrokes, isEmpty, reason: 'page mesh never arrived');
    expect(stored().single.ink, StrokeInk.marker);
    expect(_points(stored().single), _points(drawn));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await container.read(openDocumentsProvider.notifier).close(docID);
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    expect(stored().single.ink, StrokeInk.marker);
    expect(_points(stored().single), _points(drawn));
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  // ET-03: a sine curve stays open with handles after pen-up; dragging the amplitude handle changes
  // it, a touch next to it commits it as one dashed shape stroke and the tool remembers the values.
  testWidgets('line tool curves stay editable until a touch next to them', (tester) async {
    (container.read(editorSetupProvider.notifier) as _TestEditorSetup).useTool(3);
    final path = p.join(dir.path, 'curve.bnf');
    final page = PageModel(pageWidth: 210, pageHeight: 297);
    final pageID = page.pageID;

    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page],
        created: DateTime(2026),
        author: 'a',
        title: 't',
        pageList: [pageID],
        pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    List<Stroke> stored() => container.read(documentProvider(docID)).loadedPage(pageID)!.strokes;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: pageID))),
    ));
    await tester.pump();
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    Future<void> stroke(List<Offset> positions) async {
      final gesture = await tester.startGesture(origin + positions.first, kind: PointerDeviceKind.stylus);
      for (final pos in positions.skip(1)) {
        await gesture.moveTo(origin + pos);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
    }

    // Draw from (30, 60) to (90, 60): open, nothing stored yet.
    await stroke([const Offset(30, 60), const Offset(60, 60), const Offset(90, 60)]);
    expect(stored(), isEmpty);
    expect(state.activeStrokes.single.dash, isNotNull);

    // Amplitude handle: a quarter wave in (10 mm wave), 3 mm up -> drag it 2 mm further.
    await stroke([const Offset(32.5, 63), const Offset(32.5, 64), const Offset(32.5, 65)]);
    expect(stored(), isEmpty);

    // Touch next to it: committed; that touch draws nothing.
    await stroke([const Offset(100, 150), const Offset(120, 160)]);
    for (var i = 0; i < 200 && state.pendingStrokes.isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(state.activeStrokes, isEmpty);
    final committed = stored().single;
    expect(committed.kind, StrokeKind.shape);
    expect(committed.dash, const StrokeDash(on: 3, off: 2, solidFrom: 1 << 30));
    final top = committed.points.map((pt) => pt.pos.dy - 60).reduce((a, b) => a > b ? a : b);
    expect(top, closeTo(5, 0.01));
    final tool = container.read(editorSetupProvider)[0].tools[3] as LineTool;
    expect(tool.amplitude, closeTo(5, 0.01));

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  // ET-04: the pencil draws pencil strokes (width from pressure), stored as pencil after the page
  // mesh (merged per stroke in Rust) is on screen.
  testWidgets('pencil strokes are stored as pencil', (tester) async {
    (container.read(editorSetupProvider.notifier) as _TestEditorSetup).useTool(4);
    final path = p.join(dir.path, 'pencil.bnf');
    final page = PageModel(pageWidth: 210, pageHeight: 297);
    final pageID = page.pageID;
    late int docID;
    await tester.runAsync(() async {
      await (await createDocumentFile(path, DocumentModel(
        pages: [page], created: DateTime(2026), author: 'a', title: 't', pageList: [pageID], pageHeights: [page.pageHeight],
      ))).close();
      docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      await container.read(documentProvider(docID).notifier).loadWindowPages();
    });
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: pageID))),
    ));
    await tester.pump();
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    final gesture = await tester.startGesture(origin + const Offset(30, 60), kind: PointerDeviceKind.stylus);
    for (var i = 1; i <= 8; i++) {
      await gesture.moveTo(origin + Offset(30 + i * 4.0, 60 + (i.isEven ? 3.0 : -3.0)));
      await tester.pump();
    }
    expect(state.activeStrokes.single.ink, StrokeInk.pencil);
    await gesture.up();
    await tester.pump();
    for (var i = 0; i < 200 && state.pendingStrokes.isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
    }
    expect(state.pendingStrokes, isEmpty, reason: 'page mesh never arrived');
    final stored = container.read(documentProvider(docID)).loadedPage(pageID)!.strokes.single;
    expect(stored.ink, StrokeInk.pencil);
    expect(stored.points.every((pt) => pt.width > 0), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });
}
