import 'dart:async';

import 'package:betternotes/core/bnf/bnf_repository.dart';
import 'package:betternotes/core/utils/perf_log.dart';

import '../models/page/page_model.dart';
import 'document_file.dart';

/// The file behind one open document: page loading, saving and closing.
///
/// Saves run one after another in call order. Each save asks for the document metadata when it
/// actually writes (not when it was requested), so a save queued behind another one never writes
/// an outdated page list.
class DocumentStore {
  DocumentStore._(this.repository);

  final BnfRepository repository;
  Future<void> _saveChain = Future.value();
  bool _closed = false;

  /// Per page ID, the page object whose content is in the file (loaded from it or saved to it).
  /// Pages are immutable (D1), so a page that is still this object is unchanged and [save] skips
  /// encoding it (R9-07: pages leaving the loaded window were encoded on every page change).
  final Map<int, PageModel> _stored = {};

  /// [close] compacts when at least this share of the file can be freed.
  static const double closeCompactRatio = 0.1;

  /// Opens the `.bnf` file at [path]. Throws a [BnfFormatException] for invalid files.
  static Future<DocumentStore> open(String path) async => DocumentStore._(await BnfRepository.open(path));

  String get path => repository.path;
  Map<String, dynamic> get metadata => repository.metadata;
  bool hasPage(int pageID) => repository.hasPage(pageID);
  bool get isClosed => _closed;

  /// Reads the pages with [pageIDs], in that order. Pages missing from the file are left out;
  /// returns [] once the store is closed.
  ///
  /// Waits for the saves requested before, so a page that left the loaded window (save queued)
  /// and comes back right away is read in its saved version, not the older one in the file.
  Future<List<PageModel>> loadPages(List<int> pageIDs) async {
    if (pageIDs.isEmpty || _closed) return [];
    await _saveChain;
    if (_closed) return [];
    try {
      final readStart = PerfLog.now();
      final records = await repository.readPages(pageIDs);
      final decodeStart = PerfLog.now();
      final pages = await decodePages(repository, [
        for (final id in pageIDs)
          if (records[id] != null) records[id]!,
      ]);
      for (final page in pages) {
        _stored[page.pageID] = page;
      }
      PerfLog.log('loadPages ${pageIDs.length}: read ${(decodeStart - readStart).toStringAsFixed(1)} ms, '
          'decode ${(PerfLog.now() - decodeStart).toStringAsFixed(1)} ms (wall; '
          '${pages.fold<int>(0, (n, p) => n + p.strokes.length)} strokes)');
      return pages;
    } on StateError {
      print('document_store: loadPages: $path was closed while loading');
      return [];
    }
  }

  /// Saves [pages] (unchanged ones are skipped: pages still identical to the version in the file
  /// are not even encoded) and the metadata returned by [metadata] at write time. [metadata] returns null if the document is gone; nothing is written then.
  /// Compacts the file when enough garbage has piled up (keeping deleted pages: the undo history
  /// may still need them).
  Future<void> save(List<PageModel> pages, Map<String, dynamic>? Function() metadata) {
    final save = _saveChain.then((_) async {
      if (_closed) {
        print('document_store: save: $path is closed, ${pages.length} page(s) not saved');
        return;
      }
      final encodeStart = PerfLog.now();
      final changed = [
        for (final page in pages)
          if (!page.isTemp && !identical(_stored[page.pageID], page)) page,
      ];
      final encoded = await encodePages(changed);
      final currentMetadata = metadata();
      if (currentMetadata == null) return;
      final writeStart = PerfLog.now();
      final written = await repository.write(pages: encoded.pages, images: encoded.images, metadata: currentMetadata);
      for (final page in changed) {
        _stored[page.pageID] = page;
      }
      PerfLog.log('save ${pages.length} page(s), ${encoded.pages.length} encoded: encode '
          '${(writeStart - encodeStart).toStringAsFixed(1)} ms, write ${(PerfLog.now() - writeStart).toStringAsFixed(1)} ms (wall)');
      if (written && repository.shouldCompact) {
        print('document_store: compacting $path (${repository.garbageBytes} of ${repository.fileLength} bytes garbage)');
        await repository.compact();
      }
    });
    _saveChain = save.then((_) {}, onError: (_) {});
    return save;
  }

  /// Runs [action] once the saves requested before are done; saves requested meanwhile wait for
  /// it. The backup (P6-07) copies the file in here, so it never copies a half-written file.
  Future<T> exclusive<T>(Future<T> Function() action) {
    final run = _saveChain.then((_) => action());
    _saveChain = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Waits for running saves, compacts the file if that frees enough space and closes it.
  /// Pages not in [keepPages] are dropped from the file (the undo history that could bring them
  /// back ends with the document).
  Future<void> close(Set<int> keepPages) async {
    if (_closed) return;
    await _saveChain;
    _closed = true;
    try {
      final reclaimable = await repository.reclaimableBytes(keepPages);
      if (reclaimable > 0 && reclaimable >= repository.fileLength * closeCompactRatio) {
        await repository.compact(keepPages: keepPages);
      }
    } finally {
      await repository.close();
    }
  }
}
