import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:pdfx/pdfx.dart';

import '../../../core/providers/global_providers.dart';
import '../../editor/data/document_file.dart';
import '../../editor/models/page/document_model.dart';
import '../../editor/models/page/image_model.dart';
import '../../editor/models/page/page_model.dart';

/// A running or just finished PDF import, shown by the file manager's banner.
class PdfImportState {
  /// File name of the PDF.
  final String name;

  /// Pages imported so far and the page count (0 until the PDF is opened).
  final int done;
  final int total;

  /// Set when the import is finished: the new note (null if the PDF had no pages).
  final bool finished;
  final String? notePath;

  /// Set when the import failed.
  final Object? error;

  const PdfImportState({required this.name, this.done = 0, this.total = 0, this.finished = false,
      this.notePath, this.error});

  bool get running => !finished && error == null;

  PdfImportState copyWith({int? done, int? total, bool? finished, String? notePath, Object? error}) =>
      PdfImportState(name: name, done: done ?? this.done, total: total ?? this.total,
          finished: finished ?? this.finished, notePath: notePath ?? this.notePath,
          error: error ?? this.error);
}

/// Imports PDFs into notes (one at a time). Runs in this provider instead of a widget, so the
/// import keeps going while the user browses folders or opens the settings. The file manager
/// shows the state as a banner and blocks opening notes and file operations while [running]
/// (decided with the project owner 2026-11-29).
///
/// Each PDF page becomes a page with the rendered PDF page as background image, at
/// [Settings.pdfPixelsPerPoint] (developer setting). Replaced by pdfium in Rust in M6 (R3-*).
class PdfImportNotifier extends Notifier<PdfImportState?> {
  @override
  PdfImportState? build() => null;

  /// True while an import runs.
  bool get running => state?.running ?? false;

  /// Longest side of a rendered page in px, so a large page at a high resolution still fits in a
  /// GPU texture.
  static const maxImageSide = 8192;

  /// How long the "imported" message stays.
  static const doneMessageTime = Duration(seconds: 4);

  Timer? _hideTimer;

  /// Starts importing the PDF at [pdfPath] into `name.bnf` (or `name (1).bnf`, …) next to it.
  /// Returns false (and does nothing) if an import is already running.
  bool start(String pdfPath) {
    if (running) return false;
    _hideTimer?.cancel();
    state = PdfImportState(name: p.basename(pdfPath));
    unawaited(_run(pdfPath));
    return true;
  }

  /// Hides a finished or failed import's message.
  void dismiss() {
    if (running) return;
    _hideTimer?.cancel();
    state = null;
  }

  Future<void> _run(String pdfPath) async {
    try {
      final notePath = await _import(pdfPath);
      state = state!.copyWith(finished: true, notePath: notePath);
      _hideTimer = Timer(doneMessageTime, dismiss);
    } catch (e, stack) {
      print('pdf_import: failed: $e\n$stack');
      state = state!.copyWith(error: e);
    }
  }

  Future<String?> _import(String pdfPath) async {
    final pixelsPerPoint = ref.read(settingsProvider).pdfPixelsPerPoint;
    final document = await PdfDocument.openFile(pdfPath);
    int? docID;
    try {
      print('pdf_import: $pdfPath, ${document.pagesCount} pages, $pixelsPerPoint px per point');
      if (document.pagesCount == 0) return null;
      state = state!.copyWith(total: document.pagesCount);

      final notePath = await _freeBnfPath(pdfPath);
      final defaultPage = ref.read(editorSetupProvider)[0].defaultPage;
      final newDoc = DocumentModel(pages: [], defaultPage: defaultPage, author: 'name', title: 'title',
          created: DateTime.now(), pageHeights: [], pageWidths: [], pageList: []);
      await (await createDocumentFile(notePath, newDoc)).close();

      docID = await ref.read(openDocumentsProvider.notifier).open(notePath);
      if (docID == null) throw StateError('$notePath disappeared during the import');

      for (int i = 1; i <= document.pagesCount; i++) {
        final page = await document.getPage(i);
        try {
          // PDF page sizes are in points (1/72 inch); page units are millimetres.
          final height = page.height * 25.4 / 72;
          final width = page.width * 25.4 / 72;
          final scale = math.min(pixelsPerPoint.toDouble(),
              maxImageSide / math.max(page.width, page.height));

          final image = await page.render(width: page.width * scale, height: page.height * scale);
          if (image == null) throw StateError('page $i could not be rendered');

          final bytes = image.bytes;
          final background = ImageModel(height: height, width: width, position: Offset.zero,
              rotation: 0, image: await _decode(bytes), encodedBytes: bytes);
          final newPage = PageModel(pageHeight: height, pageWidth: width, backgroundImage: background);

          if (!ref.read(openDocumentsProvider).contains(docID)) {
            throw StateError('The document was closed during the import, $notePath is incomplete.');
          }
          final notifier = ref.read(documentProvider(docID).notifier);
          await notifier.modifyPages([newPage], [ref.read(documentProvider(docID)).pageList.length], []);
          await notifier.saveDoc([newPage]);
        } finally {
          await page.close();
        }
        state = state!.copyWith(done: i);
      }
      return notePath;
    } finally {
      await document.close();
      if (docID != null) await ref.read(openDocumentsProvider.notifier).close(docID);
    }
  }

  /// Path for the note created from the PDF at [pdfPath]: same folder and name with a `.bnf`
  /// extension. If that file exists, `name (1).bnf`, `name (2).bnf`, ... is used, so neither the
  /// PDF nor an existing note is overwritten.
  static Future<String> _freeBnfPath(String pdfPath) async {
    final dir = p.dirname(pdfPath);
    final name = p.basenameWithoutExtension(pdfPath);
    String candidate = p.join(dir, '$name.bnf');
    for (int i = 1; await FileSystemEntity.type(candidate) != FileSystemEntityType.notFound; i++) {
      candidate = p.join(dir, '$name ($i).bnf');
    }
    return candidate;
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }
}

final pdfImportProvider = NotifierProvider<PdfImportNotifier, PdfImportState?>(PdfImportNotifier.new);
