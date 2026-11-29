import 'dart:io';
import 'dart:math';

import 'package:betternotes/core/providers/global_providers.dart';
import 'package:betternotes/core/providers/platform_notifier.dart';
import 'package:betternotes/features/editor/components/page_widget.dart';
import 'package:betternotes/features/editor/data/document_file.dart';
import 'package:betternotes/features/editor/models/page/document_model.dart';
import 'package:betternotes/features/editor/models/page/editor_setup.dart';
import 'package:betternotes/features/editor/models/page/page_model.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/models/tools/eraser_tool.dart';
import 'package:betternotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:betternotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:betternotes/features/settings/models/settings.dart';
import 'package:betternotes/features/settings/providers/settings_notifier.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// ROADMAP FX-01: the eraser's faster hit test (set of erased IDs, cached bounding boxes) erases
/// exactly the strokes the previous one did. The reference below is the previous code.

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup(tools: [EraserTool(width: 2)], toolIndex: 0)];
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
    for (final pos in positions) {
      await gesture.moveTo(origin + pos);
      for (final s in pageStrokes) {
        if (_referenceHit(s, pos, 2)) expected.add(s.strokeID);
      }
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
}
