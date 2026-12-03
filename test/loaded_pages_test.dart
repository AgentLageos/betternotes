import 'dart:io';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/providers/document_notifier.dart' show lazyLoadRangeProvider;
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Developer setting "Loaded pages" (3–9): the loaded window is the current page and
/// `lazyLoadRangeProvider` pages on each side, and follows a change while the document is open.
void main() {
  late Directory dir;
  late ProviderContainer container;
  late String path;
  late List<PageModel> pages;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('loaded_pages_test');
    path = p.join(dir.path, 'doc.bnf');
    container = ProviderContainer();
    container.read(meshRendererEnabledProvider.notifier).set(false);      //document data only
    pages = [for (var i = 0; i < 12; i++) PageModel(pageWidth: 210, pageHeight: 100 + i.toDouble())];
    final model = DocumentModel(pages: pages, created: DateTime(2026), author: 'a', title: 't',
        pageList: [for (final page in pages) page.pageID],
        pageHeights: [for (final page in pages) page.pageHeight],
        pageWidths: [for (final page in pages) page.pageWidth]);
    await (await createDocumentFile(path, model)).close();
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  List<int> window(int docID) => [for (final page in container.read(documentProvider(docID)).pages) pages.indexWhere((o) => o.pageID == page.pageID)];

  testWidgets('the window has the set size, also when changed while the document is open', (tester) async {
    await tester.runAsync(() async {
      container.read(lazyLoadRangeProvider.notifier).set(4);      //9 pages
      final docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
      final notifier = container.read(documentProvider(docID).notifier);

      await notifier.setCurrentPageIndex(6);
      await notifier.loadWindowPages();
      expect(window(docID), [2, 3, 4, 5, 6, 7, 8, 9, 10]);
      final doc = container.read(documentProvider(docID));
      expect(doc.placeholderHeight, doc.pageTop(2));
      expect(doc.pages.any((page) => page.isTemp), isFalse);

      container.read(lazyLoadRangeProvider.notifier).set(1);      //3 pages, applied at once
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await notifier.loadWindowPages();
      expect(window(docID), [5, 6, 7]);
      expect(container.read(documentProvider(docID)).placeholderHeight, doc.pageTop(5));

      await notifier.setCurrentPageIndex(0);                       //clipped at the start
      expect(window(docID), [0, 1]);
      await notifier.loadWindowPages();
      await container.read(openDocumentsProvider.notifier).close(docID);
    });
  });
}
