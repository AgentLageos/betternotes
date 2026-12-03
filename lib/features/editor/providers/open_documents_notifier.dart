import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/document_store.dart';
import '../models/page/document_model.dart';
import '../models/page/document_view.dart';
import '../models/page/page_model.dart';
import '../rendering/decoded_images.dart';
import '../rendering/pdf_pages.dart';
import 'document_notifier.dart';

/// The open documents (their docIDs, in opening order). Opening reads the file and creates the
/// document's `documentProvider(docID)`; closing saves and closes the file.
///
/// Which tab shows which document is tracked by `tabsProvider` (tabs_notifier.dart).
class OpenDocumentsNotifier extends Notifier<List<int>> {
  /// Documents read by [open] whose provider hasn't been built yet.
  final Map<int, ({DocumentModel document, DocumentStore store, DocumentView? view})> _opened = {};

  /// Keeps each open document's (auto-disposing) provider alive until [close].
  final Map<int, ProviderSubscription<DocumentModel>> _keepAlive = {};

  @override
  List<int> build() => const [];

  /// Opens the `.bnf` file at [path] and returns the new document's docID, or null if the file
  /// doesn't exist. Throws a [BnfFormatException] for invalid files.
  ///
  /// The document opens at the page it was left on (`currentPage` in the metadata). Only that page
  /// is read here; its neighbours in the loaded window start as placeholders and are read by
  /// `DocumentNotifier.loadWindowPages` while the editor already shows, the rest on demand.
  Future<int?> open(String path) async {
    if (!await File(path).exists()) return null;
    print('open_documents: open: $path');

    final store = await DocumentStore.open(path);
    final metadata = store.metadata;

    final defaultPageJson = metadata['defaultPage'] as Map<String, dynamic>?;
    final defaultPage = defaultPageJson != null
        ? await PageModel.fromJson(defaultPageJson)
        : PageModel(pageWidth: 297, pageHeight: 210, pageColor: Colors.white70);

    var pageHeights = ((metadata['pageHeights'] as List?) ?? [0.0]).map((e) => (e as num).toDouble()).toList();
    List<double>? pageWidths = (metadata['pageWidths'] as List?)?.map((e) => (e as num).toDouble()).toList();
    var pageList = ((metadata['pageList'] as List?) ?? []).map((e) => (e as num).toInt()).toList();

    // Drop pages that are listed but not stored (e.g. added, then the app died before saving).
    final missing = pageList.where((id) => !store.hasPage(id)).toSet();
    if (missing.isNotEmpty) {
      print('open_documents: open: missing pages $missing');
      List<double> withoutMissing(List<double> values) => [
            for (var i = 0; i < pageList.length; i++)
              if (!missing.contains(pageList[i])) values[i],
          ];
      if (pageHeights.length == pageList.length) pageHeights = withoutMissing(pageHeights);
      if (pageWidths != null && pageWidths.length == pageList.length) pageWidths = withoutMissing(pageWidths);
      pageList = pageList.where((id) => !missing.contains(id)).toList();
    }

    final savedPage = (metadata['currentPage'] as num?)?.toInt() ?? 0;
    final currentPage = pageList.isEmpty ? 0 : savedPage.clamp(0, pageList.length - 1);
    final range = ref.read(lazyLoadRangeProvider);
    final firstLoaded = (currentPage - range).clamp(0, pageList.length);
    final pages = await store.loadPages([if (pageList.isNotEmpty) pageList[currentPage]]);

    // Files from before pageWidths: guess the first page's width. Each page's real size is
    // recorded when it loads (here and in DocumentNotifier.loadWindowPages) and saved with the
    // document.
    if (pageWidths == null || pageWidths.length != pageHeights.length) {
      pageWidths = List.filled(pageHeights.length, pages.firstOrNull?.pageWidth ?? defaultPage.pageWidth);
    }
    for (final page in pages) {
      final index = pageList.indexOf(page.pageID);
      if (index == -1 || index >= pageHeights.length) continue;
      pageWidths[index] = page.pageWidth;
      pageHeights[index] = page.pageHeight;
    }

    final window = [
      for (var i = firstLoaded; i < (currentPage + range + 1).clamp(0, pageList.length); i++)
        pages.where((page) => page.pageID == pageList[i]).firstOrNull ??
            PageModel(isTemp: true, pageID: pageList[i],     //placeholder in the page's real size
                pageWidth: i < pageWidths.length ? pageWidths[i] : defaultPage.pageWidth,
                pageHeight: i < pageHeights.length ? pageHeights[i] : defaultPage.pageHeight),
    ];

    final document = DocumentModel(
      pathToFile: path,
      pages: window,
      docBackgroundColor: Colors.purpleAccent,
      defaultPage: defaultPage,
      author: metadata['author'] as String? ?? '?',
      title: metadata['title'] as String? ?? '?',
      created: metadata['created'] != null ? DateTime.parse(metadata['created'] as String) : DateTime.now(),
      pageHeights: pageHeights,
      pageWidths: pageWidths,
      pageList: pageList,
      currentPageIndex: currentPage,
    );
    final opened = document.copyWith(placeholderHeight: document.pageTop(firstLoaded));

    final docID = opened.docID;
    _opened[docID] = (document: opened, store: store, view: DocumentView.fromJson(metadata['view']));
    _keepAlive[docID] = ref.listen(documentProvider(docID), (_, _) {});
    state = [...state, docID];
    print('open_documents: open: docID=$docID, ${pageList.length} pages, read ${pages.length}');
    return docID;
  }

  /// Hands the document read by [open] to its provider (called once, from its build).
  ({DocumentModel document, DocumentStore store, DocumentView? view}) takeOpened(int docID) {
    final opened = _opened.remove(docID);
    if (opened == null) throw StateError('Document $docID was not opened (or is closed)');
    return opened;
  }

  /// Runs [action] while no open document's file is written: saves requested meanwhile wait.
  /// Used by the backup (P6-07) so it never copies a half-written file.
  Future<T> whileFilesIdle<T>(Future<T> Function() action) {
    Future<T> run(Iterable<DocumentStore> stores) => stores.isEmpty
        ? action()
        : stores.first.exclusive(() => run(stores.skip(1)));
    return run([
      for (final docID in state)
        if (_opened[docID] != null) _opened[docID]!.store else ref.read(documentProvider(docID).notifier).store,
    ]);
  }

  /// Saves and closes document [docID]. Its provider is disposed once no widget watches it.
  Future<void> close(int docID) async {
    if (!state.contains(docID)) return;
    final notifier = ref.read(documentProvider(docID).notifier);
    try {
      await notifier.closeStore();
    } finally {
      _keepAlive.remove(docID)?.close();
      notifier.renderer.closeDocument(docID);
      DecodedImages.instance.release(docID);     //its pictures won't be shown again
      unawaited(PdfDocuments.close(docID));
      state = state.where((id) => id != docID).toList();
    }
  }
}

final openDocumentsProvider = NotifierProvider<OpenDocumentsNotifier, List<int>>(OpenDocumentsNotifier.new);

