import 'dart:io';

import 'package:betternotes/core/providers/global_providers.dart';
import 'package:betternotes/features/editor/data/document_file.dart';
import 'package:betternotes/features/editor/models/page/document_model.dart';
import 'package:betternotes/features/editor/models/page/page_model.dart';
import 'package:betternotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Pages outside the loaded window are shown as placeholders until they are loaded; they must have
/// the page's real size, not A4 (project owner, 2026-11-29: visible while scrolling documents with
/// other page sizes).
void main() {
  late Directory dir;
  late ProviderContainer container;
  late String path;
  final sizes = [for (var i = 0; i < 6; i++) (width: 100.0 + 50 * i, height: 150.0 + 20 * i)];
  late List<PageModel> pages;

  Future<void> writeDocument({List<double>? storedWidths}) async {
    pages = [for (final s in sizes) PageModel(pageWidth: s.width, pageHeight: s.height)];
    final model = DocumentModel(pages: pages, created: DateTime(2026), author: 'a', title: 't',
        pageList: [for (final page in pages) page.pageID],
        pageHeights: [for (final page in pages) page.pageHeight],
        pageWidths: storedWidths ?? [for (final page in pages) page.pageWidth]);
    await (await createDocumentFile(path, model)).close();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('placeholder_size_test');
    path = p.join(dir.path, 'doc.bnf');
    container = ProviderContainer();
    container.read(meshRendererEnabledProvider.notifier).set(false);      //document data only
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  testWidgets('placeholders have the size of their page', (tester) async {
    await tester.runAsync(() async {
      await writeDocument();
      final docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      final notifier = container.read(documentProvider(docID).notifier);

      final moved = notifier.setCurrentPageIndex(4);        //window 3..5, all placeholders at first
      final window = container.read(documentProvider(docID)).pages;
      expect(window.every((page) => page.isTemp), isTrue);
      for (final page in window) {
        final i = pages.indexWhere((original) => original.pageID == page.pageID);
        expect((page.pageWidth, page.pageHeight), (sizes[i].width, sizes[i].height), reason: 'page $i');
      }

      await moved;
      await notifier.loadWindowPages();
      await container.read(openDocumentsProvider.notifier).close(docID);
    });
  });

  testWidgets('wrong stored widths (files from before pageWidths) are corrected when pages load',
      (tester) async {
    await tester.runAsync(() async {
      await writeDocument(storedWidths: List.filled(sizes.length, 210));
      final open = container.read(openDocumentsProvider.notifier);
      var docID = (await open.open(path))!;
      final notifier = container.read(documentProvider(docID).notifier);
      for (final i in [2, 4, 5]) {
        await notifier.setCurrentPageIndex(i);
        await notifier.loadWindowPages();
      }
      expect(container.read(documentProvider(docID)).pageWidths, [for (final s in sizes) s.width]);
      await open.close(docID);

      docID = (await open.open(path))!;           //saved with the document
      expect(container.read(documentProvider(docID)).pageWidths, [for (final s in sizes) s.width]);
      await open.close(docID);
    });
  });
}
