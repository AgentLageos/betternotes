import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/data/document_store.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:frognotes/features/editor/rendering/tile_renderer.dart';
import 'package:path/path.dart' as p;

PagePreset builtIn(String id) => builtInPagePresets.firstWhere((p) => p.id == id);

void main() {
  group('PagePreset', () {
    test('every built-in preset matches the page it produces, and only that one', () {
      final blank = PageModel(pageWidth: 100, pageHeight: 100);
      for (final preset in builtInPagePresets) {
        final page = preset.applyTo(blank);
        expect(preset.matches(page), isTrue, reason: preset.id);
        expect(page.pageWidth, preset.width);
        expect(page.pageHeight, preset.height);
        final others = builtInPagePresets.where((o) => o != preset && o.matches(page)).map((o) => o.id);
        expect(others, isEmpty, reason: '${preset.id} also matches $others');
      }
    });

    test('lines: ruled gives horizontal lines only, squared both, blank none', () {
      final page = PageModel(pageWidth: 10, pageHeight: 10);
      final ruled = builtIn('a4_ruled_8').applyTo(page);
      expect(ruled.backgroundStrokes, isNotEmpty);
      expect(ruled.backgroundStrokes.every((s) => s.points.first.pos.dy == s.points.last.pos.dy), isTrue);
      final squared = builtIn('a4_squared_5').applyTo(page);
      expect(squared.backgroundStrokes.any((s) => s.points.first.pos.dx == s.points.last.pos.dx), isTrue);
      expect(builtIn('a4_blank').applyTo(ruled).backgroundStrokes, isEmpty);
    });

    test('content stays when a preset is applied', () {
      final stroke = Stroke(color: Colors.black, width: 1, points: [PointModel(pos: const Offset(1, 1), width: 1)]);
      final page = PageModel(pageWidth: 50, pageHeight: 50, strokes: [stroke]);
      final applied = builtIn('a5_ruled_7').applyTo(page);
      expect(applied.strokes.single.strokeID, stroke.strokeID);
      expect(applied.pageID, page.pageID);
    });

    test('a changed page no longer matches', () {
      final page = builtIn('a4_ruled_8').applyTo(PageModel(pageWidth: 1, pageHeight: 1));
      expect(builtIn('a4_ruled_8').matches(page.copyWith(pageColor: Colors.yellow)), isFalse);
      expect(builtIn('a4_ruled_8').matches(page.copyWith(pageHeight: 300)), isFalse);
      expect(builtIn('a4_ruled_8').copyWith(lineColor: Colors.red).matches(page), isFalse);
    });

    test('json round trip of a custom preset', () {
      final preset = PagePreset(name: 'Mine', width: 180, height: 240, pageColor: Colors.amber,
          lines: PageLines.squared, spacing: 4.5, lineColor: Colors.teal, lineWidth: 0.5);
      final back = PagePreset.fromJson(preset.toJson());
      expect(back.id, preset.id);
      expect(back.name, 'Mine');
      expect(back.builtIn, isFalse);
      expect(back.matches(preset.applyTo(PageModel(pageWidth: 1, pageHeight: 1))), isTrue);
    });

    test('paper sizes are recognized in both orientations', () {
      expect(PaperSize.match(210, 297), PaperSize.a4);
      expect(PaperSize.match(297, 210), PaperSize.a4);
      expect(PaperSize.match(200, 200), isNull);
    });
  });

  group('page setup in an open document', () {
    late Directory dir;
    late ProviderContainer container;
    late String path;
    late List<PageModel> pages;
    late Stroke stroke;
    late int docID;

    DocumentModel doc() => container.read(documentProvider(docID));

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('page_preset_test');
      path = p.join(dir.path, 'doc.bnf');
      stroke = Stroke(color: Colors.black, width: 1, points: [PointModel(pos: const Offset(5, 5), width: 1)]);
      pages = [
        for (var i = 0; i < 12; i++)
          PageModel(pageWidth: 100, pageHeight: 150, strokes: i == 11 ? [stroke] : const []),
      ];
      final model = DocumentModel(
        pages: pages,
        created: DateTime(2026),
        author: 'a',
        title: 't',
        pageList: [for (final page in pages) page.pageID],
        pageHeights: [for (final page in pages) page.pageHeight],
        pageWidths: [for (final page in pages) page.pageWidth],
      );
      await (await createDocumentFile(path, model)).close();
      container = ProviderContainer();
      container.read(meshRendererEnabledProvider.notifier).set(false);
    });

    tearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });

    Future<void> settle() async {
      final renderer = container.read(tileRendererProvider);
      for (var i = 0; i < 200 && !renderer.isIdle; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      await container.read(openDocumentsProvider.notifier).close(docID);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    Future<List<PageModel>> storedPages() async {
      final store = await DocumentStore.open(path);
      final result = await store.loadPages([for (final page in pages) page.pageID]);
      await store.close({for (final page in pages) page.pageID});
      return result;
    }

    testWidgets('apply to all pages also changes pages outside the loaded window', (tester) async {
      await tester.runAsync(() async {
        docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
        final notifier = container.read(documentProvider(docID).notifier);
        expect(doc().loadedPage(pages.last.pageID), isNull, reason: 'the test needs unloaded pages');

        final preset = builtIn('a4_squared_5_cream');
        await notifier.applyPageSetupToAll(preset.applyTo, defaultPage: preset.applyTo(doc().defaultPage));

        expect(doc().pageHeights, everyElement(297));
        expect(doc().pageWidths, everyElement(210));
        expect(preset.matches(doc().defaultPage), isTrue);
        for (final page in doc().pages.where((p) => !p.isTemp)) {
          expect(preset.matches(page), isTrue);
        }
        await settle();

        final stored = await storedPages();
        expect(stored.length, pages.length);
        for (final page in stored) {
          expect(preset.matches(page), isTrue, reason: 'page ${page.pageID}');
        }
        expect(stored.last.strokes.single.strokeID, stroke.strokeID, reason: 'content stays');
      });
    });

    testWidgets('apply to this page changes only that page', (tester) async {
      await tester.runAsync(() async {
        docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
        final notifier = container.read(documentProvider(docID).notifier);
        final preset = builtIn('a5_ruled_7');
        await notifier.applyPageSetup(pages.first.pageID, preset.applyTo);

        expect(doc().pageHeights.first, 210);
        expect(doc().pageHeights.skip(1), everyElement(150));
        expect(preset.matches(doc().loadedPage(pages.first.pageID)!), isTrue);
        await settle();

        final stored = await storedPages();
        expect(preset.matches(stored.first), isTrue);
        expect(stored.skip(1).every((p) => p.pageHeight == 150), isTrue);
      });
    });
  });
}
