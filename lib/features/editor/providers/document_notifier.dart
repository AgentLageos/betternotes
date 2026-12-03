import '../rendering/decoded_images.dart';
import 'dart:async';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/id_generator.dart';
import '../../../core/utils/perf_log.dart';
import '../data/document_store.dart';
import '../models/commands/command.dart';
import '../models/commands/modify_elements_command.dart';
import '../models/commands/modify_pages_command.dart';
import '../models/commands/undo_history.dart';
import '../models/page/document_model.dart';
import '../models/page/document_view.dart';
import '../models/page/image_model.dart';
import '../models/page/page_model.dart';
import '../models/page/stroke.dart';
import '../models/page/text_box_model.dart';
import '../rendering/page_renderer.dart';
import '../rendering/mesh_page_renderer.dart';
import 'open_documents_notifier.dart';

/// State of one open document (D2). Created by [OpenDocumentsNotifier.open], which also keeps it
/// alive until the document is closed; widgets watch `documentProvider(docID)`.
///
/// Responsibilities: page and element changes with undo/redo, the lazy-loading window (only the
/// pages around the current page are in memory), saving through the document's [DocumentStore],
/// and reporting changes of loaded pages to the [PageRenderer].
///
/// Async methods check [Ref.mounted] after every await: the document can be closed meanwhile.
class DocumentNotifier extends Notifier<DocumentModel> {
  DocumentNotifier(this.docID);

  final int docID;
  late DocumentStore _store;

  /// The document's file.
  DocumentStore get store => _store;

  /// Pages within this distance of the current page are loaded ([lazyLoadRangeProvider]).
  int get lazyLoadRange => ref.read(lazyLoadRangeProvider);

  /// Where the editor shows the document (zoom and centre), saved with the metadata so the
  /// document reopens there. Read from the file on open, kept current by the editor. Not part of
  /// the state: it changes on every scroll and nothing needs to rebuild for it.
  DocumentView? view;

  @override
  DocumentModel build() {
    final opened = ref.read(openDocumentsProvider.notifier).takeOpened(docID);
    _store = opened.store;
    view = opened.view;
    print("document_notifier: doc $docID uses the ${switch (renderer) { MeshPageRenderer() => 'mesh', _ => 'Dart' }} renderer");
    // The decoded pictures of the loaded pages' images are kept; others are freed (DecodedImages).
    _pinImages(opened.document.pages);
    // A changed range applies right away: the window grows or shrinks around the current page.
    ref.listen(lazyLoadRangeProvider, (previous, next) {
      if (previous != next) unawaited(setCurrentPageIndex(state.currentPageIndex));
    });
    listenSelf((previous, next) {
      if (!identical(previous?.pages, next.pages)) _pinImages(next.pages);
    });
    ref.onDispose(() => DecodedImages.instance.release(docID));
    return opened.document;
  }

  void _pinImages(List<PageModel> pages) => DecodedImages.instance.pin(docID, [
        for (final page in pages) ...[?page.backgroundImage, ...page.images],
      ]);

  PageKey _key(int pageID) => (docID: docID, pageID: pageID);

  /// The renderer of this document, chosen when it is opened (switching needs a reopen).
  late final PageRenderer renderer = ref.read(meshRendererEnabledProvider)
      ? ref.read(meshPageRendererProvider)
      : ref.read(dartPageRendererProvider);

  PageRenderer get _renderer => renderer;

  // ============================================================
  // Elements (strokes, images, text boxes)
  // ============================================================

  /// Adds and removes strokes/images/text boxes on page [pageID] and records it for undo. A text
  /// box in [addTexts] replaces the one with its ID (editing a text is one undo step).
  /// Works on pages outside the loaded window too (they are read from and saved to the file).
  /// Added strokes are appended (drawn on top), or go to [addStrokeIndexes] (positions in the
  /// stroke list after the change, same order as [addStrokes]).
  Future<void> modifyElements(int pageID, List<Stroke> addStrokes, List<ImageModel> addImages, List<int> removeStrokeIDs, List<ImageModel> removeImages,
      {List<int>? addStrokeIndexes, List<TextBoxModel> addTexts = const [], List<TextBoxModel> removeTexts = const []}) async {
    final page = await _currentPage(pageID);
    if (page == null || !ref.mounted) {
      print("document_notifier: modifyElements: page $pageID not found");
      return;
    }

    addStrokes = [for (final s in addStrokes) s.frozen()];     //the command and the page share these
    final removeStrokes = <Stroke>[];
    final removeStrokeIndexes = <int>[];
    for (var i = 0; i < page.strokes.length; i++) {
      if (!removeStrokeIDs.contains(page.strokes[i].strokeID)) continue;
      removeStrokes.add(page.strokes[i]);
      removeStrokeIndexes.add(i);
    }
    final removeImageIDs = removeImages.map((s) => s.imageID).toList();
    final removeImageIndexes = [for (final img in removeImages) page.images.indexWhere((i) => i.imageID == img.imageID)];
    // A replaced text box (same ID as an added one) counts as removed, so undo brings it back.
    final removeTextIDs = {for (final t in [...removeTexts, ...addTexts]) t.textID};
    final removedTexts = <TextBoxModel>[];
    final removedTextIndexes = <int>[];
    for (var i = 0; i < page.texts.length; i++) {
      if (!removeTextIDs.contains(page.texts[i].textID)) continue;
      removedTexts.add(page.texts[i]);
      removedTextIndexes.add(i);
    }

    final command = ModifyElementsCommand(addedStrokes: addStrokes, addedImages: addImages, removedStrokes: removeStrokes, removedImages: removeImages,
        removedStrokeIndexes: removeStrokeIndexes, removedImageIndexes: removeImageIndexes, addedStrokeIndexes: addStrokeIndexes,
        addedTexts: addTexts, removedTexts: removedTexts, removedTextIndexes: removedTextIndexes, pageID: pageID);
    _addCommands([command]);
    await modifyElementsExecute(pageID, addStrokes, addImages, removeStrokeIDs, removeImageIDs, addStrokeIndexes: addStrokeIndexes,
        addTexts: addTexts, removeTextIDs: [for (final t in removeTexts) t.textID], addTextIndexes: _textIndexesAfter(command));
  }

  /// Applies a stroke/image change to page [pageID] without recording it (used by undo/redo).
  ///
  /// Added elements go to the end of the page's lists (drawn on top), or, with
  /// [addStrokeIndexes] / [addImageIndexes] (undo of a removal, partial eraser), to those
  /// positions.
  ///
  /// The change is idempotent: elements are removed by ID, and added elements replace elements
  /// with the same ID. That allows applying it to the file and, if the page got loaded meanwhile,
  /// to the loaded window as well.
  Future<void> modifyElementsExecute(int pageID, List<Stroke> addStrokes, List<ImageModel> addImages, List<int> removeStrokeIDs, List<int> removeImageIDs,
      {List<int>? addStrokeIndexes, List<int>? addImageIndexes,
      List<TextBoxModel> addTexts = const [], List<int> removeTextIDs = const [], List<int>? addTextIndexes}) async {
    final addedStrokeIDs = {for (final s in addStrokes) s.strokeID};
    final addedImageIDs = {for (final i in addImages) i.imageID};
    final changedTextIDs = {...removeTextIDs, for (final t in addTexts) t.textID};
    PageModel apply(PageModel page) => page.copyWith(
      texts: changedTextIDs.isEmpty ? null : _insertAt(page.texts.where((t) => !changedTextIDs.contains(t.textID)).toList(), addTexts, addTextIndexes),
      images: _insertAt(page.images.where((img) => !removeImageIDs.contains(img.imageID) && !addedImageIDs.contains(img.imageID)).toList(), addImages, addImageIndexes),
      strokes: _insertAt(page.strokes.where((stroke) => !removeStrokeIDs.contains(stroke.strokeID) && !addedStrokeIDs.contains(stroke.strokeID)).toList(), addStrokes, addStrokeIndexes),
    );

    if (state.loadedPage(pageID) == null) {
      // Not in the loaded window: change the stored page.
      final page = await _currentPage(pageID);
      if (!ref.mounted) return;
      if (page == null) {
        print("document_notifier: modifyElementsExecute: page $pageID not found");
        return;
      }
      await saveDoc([apply(page)]);
      if (!ref.mounted) return;
    }

    final loaded = state.loadedPage(pageID);
    if (loaded != null) {
      _replacePage(apply(loaded));
      await _renderer.updateStrokes(_key(pageID), state.loadedPage(pageID)!, addStrokes, removeStrokeIDs);
    }
  }

  /// [list] with [items] appended, or inserted at [indexes] (same order as [items]; positions in
  /// the resulting list). Inserting in ascending order of position restores a list from which
  /// the items were removed at those positions.
  static List<T> _insertAt<T>(List<T> list, List<T> items, List<int>? indexes) {
    if (indexes == null || indexes.length != items.length) return [...list, ...items];
    final order = [for (var i = 0; i < items.length; i++) i]..sort((a, b) => indexes[a].compareTo(indexes[b]));
    final result = [...list];
    for (final i in order) {
      result.insert(indexes[i] < 0 ? result.length : min(indexes[i], result.length), items[i]);
    }
    return result;
  }

  /// Current version of page [pageID]: the loaded one, or the one stored in the file.
  /// Waits for a page of the window that is still loading. Returns null if there is no such page.
  Future<PageModel?> _currentPage(int pageID) async {
    if (state.pages.any((p) => p.pageID == pageID && p.isTemp)) {
      await loadWindowPages();
      if (!ref.mounted) return null;
    }
    return state.loadedPage(pageID) ?? (await _store.loadPages([pageID])).firstOrNull;
  }

  void _replacePage(PageModel page) {
    state = state.copyWith(pages: [
      for (final p in state.pages) p.pageID == page.pageID ? page : p,
    ]);
  }

  // ============================================================
  // Pages
  // ============================================================

  /// Inserts [addPages] at [addPageIndexes] (positions in the page list) and removes
  /// [removePageIDs], and records it for undo.
  Future<void> modifyPages(List<PageModel> addPages, List<int> addPageIndexes, List<int> removePageIDs) async {
    // Give added pages fresh IDs if their ID is already in use, so the command stored for
    // undo/redo and the state contain the same IDs.
    addPages = _withUniquePageIDs(state, addPages);

    // Remember where each removed page was in pageList (the whole document, not the loaded
    // window in pages), so undo re-inserts it at the same position.
    final removePages = <PageModel>[];
    final removePageIndexes = <int>[];
    for (final id in removePageIDs) {
      final position = state.pageList.indexOf(id);
      if (position == -1) continue;
      final page = await _currentPage(id);        //loaded or read from the file, for undo
      if (!ref.mounted) return;
      if (page == null) continue;
      removePages.add(page);
      removePageIndexes.add(position);
    }

    _addCommands([ModifyPagesCommand(addPages: addPages, addPageIndexes: addPageIndexes, removePages: removePages, removePageIndexes: removePageIndexes)]);
    await modifyPagesExecute(addPages, addPageIndexes, removePageIDs);
  }

  /// Applies a page change without recording it (used by undo/redo).
  Future<void> modifyPagesExecute(List<PageModel> addPages, List<int> addPageIndexes, List<int> removePageIDs) async {
    final doc = state;
    addPages = _withUniquePageIDs(doc, addPages);         //duplicate page IDs cause duplicate widget keys (red screen)
    print("document_notifier: modifyPagesExecute: add ${addPages.map((p) => p.pageID).toList()} at $addPageIndexes, remove $removePageIDs, pages: ${doc.pageList.length}");

    final pages = [...doc.pages];
    final pageHeights = [...doc.pageHeights];
    final pageWidths = [...doc.pageWidths];
    var pageList = [...doc.pageList];

    // addPageIndexes are positions in pageList (the whole document). pages is only the loaded
    // window, so the page is just appended there; setCurrentPageIndex below rebuilds the window in
    // pageList order (and saves pages that end up outside of it).
    for (int i = 0; i < addPageIndexes.length; i++) {
      final position = addPageIndexes[i].clamp(0, pageList.length);
      pages.add(addPages[i]);
      pageHeights.insert(position, addPages[i].pageHeight);
      pageWidths.insert(position, addPages[i].pageWidth);
      pageList.insert(position, addPages[i].pageID);
    }

    final indices = removePageIDs
        .map((id) => pageList.indexOf(id))
        .where((index) => index != -1)
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    for (final index in indices) {
      pageHeights.removeAt(index);
      pageWidths.removeAt(index);
    }
    pageList = pageList.where((id) => !removePageIDs.contains(id)).toList();

    state = doc.copyWith(
      pages: pages.where((page) => !removePageIDs.contains(page.pageID)).toList(),
      pageList: pageList,
      pageHeights: pageHeights,
      pageWidths: pageWidths,
    );

    final currentPage = doc.currentPageIndex.clamp(0, pageList.isEmpty ? 0 : pageList.length - 1);
    await setCurrentPageIndex(currentPage);
  }

  /// Returns [addPages] with a new ID for every page whose ID already exists in [doc]
  /// (loaded or not) or appears earlier in [addPages].
  List<PageModel> _withUniquePageIDs(DocumentModel doc, List<PageModel> addPages) {
    final usedIDs = {...doc.pageList, ...doc.pages.map((p) => p.pageID)};
    return [
      for (final p in addPages)
        if (usedIDs.add(p.pageID))
          p
        else
          () {
            final newPage = p.copyWith(pageID: IdGenerator.next());
            usedIDs.add(newPage.pageID);
            print("document_notifier: _withUniquePageIDs: duplicate page ID ${p.pageID}, new ID ${newPage.pageID}");
            return newPage;
          }(),
    ];
  }

  // ============================================================
  // Lazy loading
  // ============================================================

  /// Moves the loaded window to [currentPage] (a position in the page list): pages leaving the
  /// window are saved and dropped from memory, new pages are added as placeholders and loaded in
  /// the background.
  Future<void> setCurrentPageIndex(int currentPage) async {
    final start = PerfLog.now();
    final doc = state;

    final newPages = <PageModel>[];
    for (int i = currentPage - lazyLoadRange; i < currentPage + lazyLoadRange + 1; i++) {
      if (i < 0 || i >= doc.pageList.length) continue;
      final id = doc.pageList[i];
      newPages.add(doc.pages.where((p) => p.pageID == id).firstOrNull ??
          PageModel(isTemp: true, pageID: id,     //placeholder in the page's real size
              pageWidth: i < doc.pageWidths.length ? doc.pageWidths[i] : doc.defaultPage.pageWidth,
              pageHeight: i < doc.pageHeights.length ? doc.pageHeights[i] : doc.defaultPage.pageHeight));
    }

    final removePages = doc.pages.where((page) => !newPages.contains(page)).toList();
    final saveStart = PerfLog.now();
    unawaited(saveDoc(removePages));         //pages leaving the loaded window
    final hideStart = PerfLog.now();
    _renderer.hidePages(removePages.map((p) => _key(p.pageID)));
    PerfLog.log('setCurrentPageIndex: window ${(saveStart - start).toStringAsFixed(1)} ms, save call '
        '${(hideStart - saveStart).toStringAsFixed(1)} ms, hidePages ${(PerfLog.now() - hideStart).toStringAsFixed(1)} ms');

    state = doc.copyWith(
      placeholderHeight: doc.pageTop(currentPage - lazyLoadRange),
      currentPageIndex: currentPage,
      pages: newPages,
    );
    PerfLog.log('setCurrentPageIndex $currentPage: ${removePages.length} page(s) out, '
        '${newPages.where((p) => p.isTemp).length} to load, sync part ${(PerfLog.now() - start).toStringAsFixed(1)} ms');

    unawaited(loadWindowPages());          //load pages in the background
  }

  /// Loads the placeholder pages of the window from the file and shows all loaded pages of the
  /// window in the renderer (it skips pages that are rendered already).
  Future<void> loadWindowPages() async {
    final pagesToLoad = <int>[];
    final toShow = <PageModel>[];
    for (final page in state.pages) {
      if (page.isTemp) {
        pagesToLoad.add(page.pageID);
      } else {
        toShow.add(page);
      }
    }

    final loadStart = PerfLog.now();
    final loadedByID = {for (final p in await _store.loadPages(pagesToLoad)) p.pageID: p};
    if (!ref.mounted) return;
    if (pagesToLoad.isNotEmpty) {
      PerfLog.log('loadWindowPages: ${pagesToLoad.length} page(s) loaded in ${(PerfLog.now() - loadStart).toStringAsFixed(1)} ms (wall)');
    }
    final applyStart = PerfLog.now();

    // The state may have changed while the pages were loading (undo/redo, pages added or removed,
    // window moved). Apply the loaded pages to the current state, replacing only placeholders.
    if (loadedByID.isNotEmpty) {
      // Record the loaded pages' sizes (files from before pageWidths only had a guess for them).
      final heights = [...state.pageHeights];
      final widths = [...state.pageWidths];
      for (final page in loadedByID.values) {
        final index = state.pageList.indexOf(page.pageID);
        if (index == -1) continue;
        heights[index] = page.pageHeight;
        widths[index] = page.pageWidth;
      }
      state = state.copyWith(pageHeights: heights, pageWidths: widths, pages: [
        for (final page in state.pages)
          if (page.isTemp && loadedByID[page.pageID] != null) loadedByID[page.pageID]! else page,
      ]);
      toShow.addAll(loadedByID.values.where((p) => state.loadedPage(p.pageID) == p));
    }
    PerfLog.log('loadWindowPages: state update ${(PerfLog.now() - applyStart).toStringAsFixed(1)} ms');

    for (final page in toShow) {
      // A page shown earlier may have changed while the pages were loading.
      final current = state.loadedPage(page.pageID);
      if (current != null) _renderer.showPage(_key(page.pageID), current);
    }
    if (pagesToLoad.isNotEmpty) {
      PerfLog.log('loadWindowPages: applied and shown in ${(PerfLog.now() - applyStart).toStringAsFixed(1)} ms');
    }
  }

  /// Renders all loaded pages from scratch (after page size changes).
  Future<void> _resizeAllLoadedPages() async {
    for (final page in state.pages) {
      if (page.isTemp) continue;
      await _renderer.resizePage(_key(page.pageID), page);
      if (!ref.mounted) return;
    }
  }

  // ============================================================
  // Page setup (loaded pages only, not undoable; see roadmap)
  // ============================================================

  /// Applies [change] to every loaded page and keeps [DocumentModel.pageHeights] and
  /// [DocumentModel.pageWidths] in sync.
  void _changeLoadedPages(PageModel Function(PageModel page) change, {Color? docBackgroundColor}) {
    final pages = [for (final p in state.pages) p.isTemp ? p : change(p)];
    final heights = [...state.pageHeights];
    final widths = [...state.pageWidths];
    for (final page in pages) {
      final index = state.pageList.indexOf(page.pageID);
      if (!page.isTemp && index != -1 && index < heights.length) heights[index] = page.pageHeight;
      if (!page.isTemp && index != -1 && index < widths.length) widths[index] = page.pageWidth;
    }
    state = state.copyWith(pages: pages, pageHeights: heights, pageWidths: widths,
        docBackgroundColor: docBackgroundColor);
  }

  Future<void> setAllPageSizes(double width, double height) async {
    _changeLoadedPages((p) => p.copyWith(pageWidth: width, pageHeight: height));
    await _resizeAllLoadedPages();
  }

  Future<void> setPageSize(int pageID, double width, double height) async {
    _changeLoadedPages((p) => p.pageID == pageID ? p.copyWith(pageWidth: width, pageHeight: height) : p);
    final page = state.loadedPage(pageID);
    if (page == null) return;
    await _renderer.resizePage(_key(pageID), page);
  }

  void setPageColor(int pageID, Color color) =>
      _changeLoadedPages((p) => p.pageID == pageID ? p.copyWith(pageColor: color) : p);

  void setAllPageColors(Color color) =>
      _changeLoadedPages((p) => p.copyWith(pageColor: color), docBackgroundColor: color);

  Future<void> setAllBackgroundSpacing(List<double> horizontalSpaces, List<double> verticalSpaces, Color strokeColor, double strokeWidth) async {
    for (final page in state.pages) {
      if (page.isTemp) continue;
      await setBackgroundSpacing(page.pageID, horizontalSpaces, verticalSpaces, strokeColor, strokeWidth);
      if (!ref.mounted) return;
    }
  }

  Future<void> setBackgroundSpacing(int pageID, List<double> horizontalSpaces, List<double> verticalSpaces, Color strokeColor, double strokeWidth) async {
    final page = state.loadedPage(pageID);
    if (page == null) return;
    final newPage = page.withBackgroundSpacing(horizontalSpaces, verticalSpaces, strokeColor, strokeWidth);
    _replacePage(newPage);
    await _renderer.updateBackground(_key(pageID), newPage);
  }

  void setDefaultPage(PageModel newDefaultPage) => state = state.copyWith(defaultPage: newDefaultPage);

  /// Applies a page setup [change] (size, color, background; e.g. [PagePreset.applyTo]) to the
  /// loaded page [pageID] and renders it again.
  Future<void> applyPageSetup(int pageID, PageModel Function(PageModel page) change) async {
    if (state.loadedPage(pageID) == null) {
      final page = await _currentPage(pageID);
      if (page == null || !ref.mounted) return;
      if (state.loadedPage(pageID) == null) {
        await _changeStoredPages([pageID], change);
        return;
      }
    }
    _changeLoadedPages((p) => p.pageID == pageID ? change(p) : p);
    await _rerender(pageID);
  }

  /// Applies a page setup [change] to every page of the document: the loaded ones in memory,
  /// the others in the file. [change] must give the same result when applied twice (a page that
  /// enters the loaded window meanwhile gets it again). [defaultPage], if given, becomes the
  /// page that new pages of this document copy.
  Future<void> applyPageSetupToAll(PageModel Function(PageModel page) change, {PageModel? defaultPage}) async {
    // Placeholders in the window are being loaded: wait for them, so they are changed in memory.
    if (state.pages.any((p) => p.isTemp)) {
      await loadWindowPages();
      if (!ref.mounted) return;
    }
    if (defaultPage != null) state = state.copyWith(defaultPage: defaultPage);

    final loadedIDs = [for (final p in state.pages) if (!p.isTemp) p.pageID];
    _changeLoadedPages(change);
    for (final id in loadedIDs) {
      await _rerender(id);
      if (!ref.mounted) return;
    }

    final stored = [for (final id in state.pageList) if (!loadedIDs.contains(id)) id];
    const batch = 20;     // keeps memory low for long documents
    for (var i = 0; i < stored.length; i += batch) {
      await _changeStoredPages(stored.sublist(i, min(i + batch, stored.length)), change);
      if (!ref.mounted) return;
    }
  }

  /// Applies [change] to pages outside the loaded window by rewriting them in the file, and
  /// keeps [DocumentModel.pageHeights] / [DocumentModel.pageWidths] in sync. Pages that entered
  /// the window meanwhile are changed in memory as well.
  Future<void> _changeStoredPages(List<int> pageIDs, PageModel Function(PageModel page) change) async {
    final pages = await _store.loadPages(pageIDs);
    if (!ref.mounted || pages.isEmpty) return;
    final changed = [for (final p in pages) change(p)];
    final heights = [...state.pageHeights];
    final widths = [...state.pageWidths];
    for (final page in changed) {
      final index = state.pageList.indexOf(page.pageID);
      if (index != -1 && index < heights.length) heights[index] = page.pageHeight;
      if (index != -1 && index < widths.length) widths[index] = page.pageWidth;
    }
    state = state.copyWith(pageHeights: heights, pageWidths: widths);
    await saveDoc(changed);
    if (!ref.mounted) return;

    for (final page in changed) {
      if (state.loadedPage(page.pageID) == null) continue;
      _changeLoadedPages((p) => p.pageID == page.pageID ? change(p) : p);
      await _rerender(page.pageID);
      if (!ref.mounted) return;
    }
  }

  /// Renders a loaded page again after a page setup change (size and background).
  Future<void> _rerender(int pageID) async {
    final page = state.loadedPage(pageID);
    if (page == null) return;
    await _renderer.resizePage(_key(pageID), page);
    if (!ref.mounted) return;
    final current = state.loadedPage(pageID);
    if (current != null) await _renderer.updateBackground(_key(pageID), current);
  }

  // ============================================================
  // Undo / redo
  // ============================================================

  void _addCommands(List<Command> commands) {
    final history = pushCommands((commands: state.commands, index: state.commandIndex), commands, state.maxAmountCommands);
    state = state.copyWith(commands: history.commands, commandIndex: history.index);
  }

  /// True while an undo or redo runs. Both read the command index, await the page changes and
  /// then write the index back, so a second call during that time would repeat the same command.
  bool _undoRedoRunning = false;

  Future<void> undo() => _exclusive(() async {
    final doc = state;
    if (doc.commandIndex <= 0) return;
    final command = doc.commands[doc.commandIndex - 1];
    print("document_notifier: undo: ${command.runtimeType} at ${doc.commandIndex - 1} (commands: ${doc.commands.length})");

    if (command is ModifyElementsCommand) {
      await modifyElementsExecute(command.pageID, command.removedStrokes, command.removedImages,
          [for (final s in command.addedStrokes) s.strokeID], [for (final i in command.addedImages) i.imageID],
          addStrokeIndexes: command.removedStrokeIndexes, addImageIndexes: command.removedImageIndexes,
          addTexts: command.removedTexts, addTextIndexes: command.removedTextIndexes,
          removeTextIDs: [for (final t in command.addedTexts) t.textID]);
    } else if (command is ModifyPagesCommand) {
      await modifyPagesExecute(command.removePages, command.removePageIndexes,
          [for (final p in command.addPages) p.pageID]);
    }
    if (ref.mounted) state = state.copyWith(commandIndex: doc.commandIndex - 1);
  });

  Future<void> redo() => _exclusive(() async {
    final doc = state;
    if (doc.commandIndex >= doc.commands.length) return;
    final command = doc.commands[doc.commandIndex];
    print("document_notifier: redo: ${command.runtimeType} at ${doc.commandIndex} (commands: ${doc.commands.length})");

    if (command is ModifyElementsCommand) {
      await modifyElementsExecute(command.pageID, command.addedStrokes, command.addedImages,
          [for (final s in command.removedStrokes) s.strokeID], [for (final i in command.removedImages) i.imageID],
          addStrokeIndexes: command.addedStrokeIndexes,
          addTexts: command.addedTexts, removeTextIDs: [for (final t in command.removedTexts) t.textID],
          addTextIndexes: _textIndexesAfter(command));
    } else if (command is ModifyPagesCommand) {
      await modifyPagesExecute(command.addPages, command.addPageIndexes,
          [for (final p in command.removePages) p.pageID]);
    }
    if (ref.mounted) state = state.copyWith(commandIndex: doc.commandIndex + 1);
  });

  /// Where [command] puts its added text boxes: an edited box stays at its place in the drawing
  /// order, new ones go on top (-1).
  static List<int> _textIndexesAfter(ModifyElementsCommand command) => [
        for (final t in command.addedTexts)
          switch (command.removedTexts.indexWhere((r) => r.textID == t.textID)) {
            -1 => -1,
            final i => command.removedTextIndexes[i],
          },
      ];

  Future<void> _exclusive(Future<void> Function() action) async {
    if (_undoRedoRunning) return;
    _undoRedoRunning = true;
    try {
      await action();
    } finally {
      _undoRedoRunning = false;
    }
  }

  // ============================================================
  // Saving
  // ============================================================

  /// Saves [pages] (unchanged ones are skipped) and the document metadata.
  Future<void> saveDoc(List<PageModel> pages) =>
      _store.save(pages, () => ref.mounted ? state.toMetadata(view: view) : null);

  /// Saves all loaded pages.
  Future<void> save() => saveDoc(state.pages);

  /// Saves the loaded pages and closes the file (compacting it if worthwhile). Called by
  /// [OpenDocumentsNotifier.close]; the document can't be saved afterwards.
  Future<void> closeStore() async {
    await save();
    await _store.close(state.pageList.toSet());
  }
}

final documentProvider = NotifierProvider.autoDispose.family<DocumentNotifier, DocumentModel, int>(DocumentNotifier.new);


/// Pages within this distance of an open document's current page are loaded (default 1: three
/// pages). Set by the settings notifier from the developer setting "Loaded pages"; a separate
/// provider, so documents don't depend on the settings file (tests set it directly).
final lazyLoadRangeProvider = NotifierProvider<LazyLoadRangeNotifier, int>(LazyLoadRangeNotifier.new);

class LazyLoadRangeNotifier extends Notifier<int> {
  static const int defaultRange = 1;

  @override
  int build() => defaultRange;

  void set(int value) => state = value;
}
