import 'dart:io';
import 'dart:math';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/features/editor/components/page_widget.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/editing/partial_erase.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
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

/// ROADMAP FX-01: the eraser's faster hit test (set of erased IDs, cached bounding boxes) erases
/// exactly the strokes the previous one did. The reference below is the previous code, applied at
/// the eraser steps between two events (R10-02: the path is covered, so fast moves skip nothing).
/// R10-02: the partial eraser cuts strokes; the pieces keep their stroke's place, undo restores.

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

/// The eraser of the test (set before the editor setup is first read).
EraserTool _eraser = EraserTool(width: 2);

class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup(tools: [_eraser], toolIndex: 0)];
}

double _distanceToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final t = ab.distanceSquared == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// The hit test before FX-01 (bounding box walked per call, then distance to each segment).
bool _referenceHit(Stroke stroke, Offset pos, double radius) {
  if (stroke.points.isEmpty) return false;
  double minX = stroke.points.first.pos.dx, maxX = minX, minY = stroke.points.first.pos.dy, maxY = minY;
  for (final pt in stroke.points) {
    minX = min(minX, pt.pos.dx - pt.width / 2);
    maxX = max(maxX, pt.pos.dx + pt.width / 2);
    minY = min(minY, pt.pos.dy - pt.width / 2);
    maxY = max(maxY, pt.pos.dy + pt.width / 2);
  }
  if (pos.dx < minX - radius || pos.dx > maxX + radius || pos.dy < minY - radius || pos.dy > maxY + radius) return false;
  if (stroke.points.length == 1) return (stroke.points.first.pos - pos).distance < radius + stroke.points.first.width / 2;
  for (var i = 0; i < stroke.points.length - 1; i++) {
    final r = radius + max(stroke.points[i].width, stroke.points[i + 1].width) / 2;
    if (_distanceToSegment(pos, stroke.points[i].pos, stroke.points[i + 1].pos) < r) return true;
  }
  return false;
}

void main() {
  late Directory dir;
  late ProviderContainer container;

  setUp(() async {
    _eraser = EraserTool(width: 2);
    dir = await Directory.systemTemp.createTemp('eraser_test');
    container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(dir.path, dir.path)),
      settingsProvider.overrideWith(_TestSettings.new),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
    ]);
    // Hit testing is the same with both renderers; the classic one needs no Rust library.
    container.read(meshRendererEnabledProvider.notifier).set(false);
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  testWidgets('a long eraser drag erases the same strokes as the previous hit test', (tester) async {
    final random = Random(7);
    final strokes = [
      for (var i = 0; i < 300; i++)
        () {
          final start = Offset(10 + random.nextDouble() * 180, 10 + random.nextDouble() * 270);
          final n = random.nextInt(3) == 0 ? 1 : 2 + random.nextInt(20);
          return Stroke(color: Colors.black, width: -1, points: [
            for (var j = 0; j < n; j++)
              PointModel(pos: start + Offset(j * 0.8, sin(j * 0.7) * 2), width: 0.2 + random.nextDouble()),
          ]);
        }(),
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
    final pageStrokes = container.read(documentProvider(docID)).loadedPage(page.pageID)!.strokes;

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID))),
    ));
    await tester.pump();
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    // One drag without lifting, zig-zag over the page.
    final positions = [
      for (var row = 0; row < 6; row++)
        for (var s = 0; s <= 60; s++) Offset(row.isEven ? 10 + s * 3.0 : 190 - s * 3.0, 20 + row * 45.0 + (s % 5) * 4),
    ];
    final expected = <int>{};
    final gesture = await tester.startGesture(origin + positions.first, kind: PointerDeviceKind.stylus);
    Offset? previous;
    for (final pos in positions) {
      await gesture.moveTo(origin + pos);
      for (final step in eraserSteps(previous, pos, 2)) {
        for (final s in pageStrokes) {
          if (_referenceHit(s, step, 2)) expected.add(s.strokeID);
        }
      }
      previous = pos;
      final erased = [for (final s in state.erasedStrokes) s.strokeID];
      expect(erased.toSet(), expected, reason: 'after eraser at $pos');
      expect(erased.length, erased.toSet().length, reason: 'a stroke was erased twice');
    }
    expect(expected.length, greaterThan(30), reason: 'the drag should erase a fair number of strokes');

    await gesture.up();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    final left = {for (final s in container.read(documentProvider(docID)).loadedPage(page.pageID)!.strokes) s.strokeID};
    expect(left.intersection(expected), isEmpty, reason: 'erased strokes are still on the page');
    expect(left.length, strokes.length - expected.length);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  testWidgets('the partial eraser cuts strokes in place; undo and redo keep the order', (tester) async {
    // Three horizontal lines; a vertical drag at x = 100 cuts each in two. A dot far away stays.
    Stroke line(double y) => Stroke(color: Colors.black, width: -1, points: [
          for (var x = 20.0; x <= 180; x += 1) PointModel(pos: Offset(x, y), width: 0.5),
        ]);
    final dot = Stroke(color: Colors.red, width: -1, points: [PointModel(pos: const Offset(20, 250), width: 1)]);
    final strokes = [line(50), line(60), dot, line(70)];
    _eraser = EraserTool(width: 2, partial: true);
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
    List<Stroke> pageStrokes() => container.read(documentProvider(docID)).loadedPage(page.pageID)!.strokes;
    final before = [for (final s in pageStrokes()) s.strokeID];

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID))),
    ));
    await tester.pump();
    final state = tester.state<PageWidgetState>(find.byType(PageWidget));
    final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);

    // One fast move from above the lines to below them (two events 40 mm apart).
    final gesture = await tester.startGesture(origin + const Offset(100, 40), kind: PointerDeviceKind.stylus);
    await gesture.moveTo(origin + const Offset(100, 41));
    await gesture.moveTo(origin + const Offset(100, 81));
    expect({for (final s in state.erasedStrokes) s.strokeID}, {before[0], before[1], before[3]},
        reason: 'all three lines are cut, the dot is not');
    await gesture.up();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    final after = pageStrokes();
    expect(after.length, 7, reason: 'two pieces per line plus the dot');
    expect(after[4].strokeID, before[2], reason: 'the dot keeps its place between the pieces');
    for (final (i, y) in [(0, 50.0), (2, 60.0), (5, 70.0)]) {
      final left = after[i], right = after[i + 1];
      expect(left.points.first.pos, Offset(20, y));
      expect(left.points.last.pos.dx, closeTo(100 - 2.25, 1e-6), reason: 'cap ends at the eraser edge (radius 2 + half width)');
      expect(right.points.first.pos.dx, closeTo(100 + 2.25, 1e-6));
      expect(right.points.last.pos, Offset(180, y));
    }

    final notifier = container.read(documentProvider(docID).notifier);
    await tester.runAsync(notifier.undo);
    expect([for (final s in pageStrokes()) s.strokeID], before, reason: 'undo restores the strokes in order');
    await tester.runAsync(notifier.redo);
    expect([for (final s in pageStrokes()) s.strokeID], [for (final s in after) s.strokeID], reason: 'redo restores the pieces in order');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
  });

  for (final back in [true, false]) {
    testWidgets('after erasing, the tool before the eraser is selected again (option ${back ? 'on' : 'off'})', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final line = Stroke(color: Colors.black, width: -1, points: [
        for (var x = 20.0; x <= 180; x += 1) PointModel(pos: Offset(x, 50), width: 0.5),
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
      setup.state = [EditorSetup(tools: [PenTool(), EraserTool(width: 2, returnToPrevious: back)], toolIndex: 0)];
      await tester.runAsync(() => setup.setToolIndex(0, 1));      // pen -> eraser

      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Material(child: PageWidget(docID: docID, pageIndex: 0, pageID: page.pageID))),
      ));
      await tester.pump();
      final origin = tester.getTopLeft(find.descendant(of: find.byType(PageWidget), matching: find.byType(Stack)).first);
      final gesture = await tester.startGesture(origin + const Offset(100, 40), kind: PointerDeviceKind.stylus);
      await gesture.moveTo(origin + const Offset(100, 60));
      await tester.runAsync(() async {
        await gesture.up();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(container.read(documentProvider(docID)).loadedPage(page.pageID)!.strokes, isEmpty, reason: 'the line is erased');
      expect(container.read(editorSetupProvider)[0].toolIndex, back ? 0 : 1);

      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => container.read(openDocumentsProvider.notifier).close(docID));
    });
  }

  test('the return option is on by default and stored with the eraser and the selection tool', () {
    expect(EraserTool().returnToPrevious, isTrue);
    expect(EraserTool.fromJson(EraserTool(returnToPrevious: false).toJson()).returnToPrevious, isFalse);
    final old = EraserTool().toJson()..remove('returnToPrevious');
    expect(EraserTool.fromJson(old).returnToPrevious, isTrue);
    expect(SelectionTool().returnToPrevious, isTrue);
    expect(SelectionTool.fromJson(SelectionTool(returnToPrevious: false).toJson()).returnToPrevious, isFalse);
    final oldSelection = SelectionTool().toJson()..remove('returnToPrevious');
    expect(SelectionTool.fromJson(oldSelection).returnToPrevious, isTrue);
  });
}
