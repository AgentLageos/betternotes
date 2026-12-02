import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/bnf/bnf_repository.dart';
import '../../../core/providers/global_providers.dart';
import '../../../core/utils/id_generator.dart';
import '../../../src/rust/api/pdf.dart';
import '../../editor/data/document_file.dart';
import '../../editor/models/page/document_model.dart';
import '../../editor/models/page/image_model.dart';
import '../../editor/models/page/page_model.dart';
import '../../editor/rendering/pdf_pages.dart';

/// A running or just finished PDF import, shown by the file manager's banner.
class PdfImportState {
  /// File name of the PDF.
  final String name;

  /// Path of the PDF.
  final String path;

  /// Pages done and the page count, for the old import (pages as images); 0 otherwise.
  final int done;
  final int total;

  /// Set when the import is finished: the new note (null if the PDF had no pages).
  final bool finished;
  final String? notePath;

  /// Set when the PDF is password-protected: the import waits for [PdfImportNotifier.retry] with
  /// the password. [wrongPassword]: a password was given and didn't fit.
  final bool needsPassword;
  final bool wrongPassword;

  /// Set when the import failed.
  final Object? error;

  const PdfImportState({required this.name, required this.path, this.done = 0, this.total = 0, this.finished = false,
      this.notePath, this.needsPassword = false, this.wrongPassword = false, this.error});

  bool get running => !finished && error == null && !needsPassword;

  PdfImportState copyWith({int? done, int? total, bool? finished, String? notePath, Object? error}) =>
      PdfImportState(name: name, path: path, done: done ?? this.done, total: total ?? this.total,
          finished: finished ?? this.finished, notePath: notePath ?? this.notePath, error: error ?? this.error);
}

/// Thrown when pdfium can't be loaded on this platform.
class PdfUnsupportedException implements Exception {
  @override
  String toString() => 'PDF import is not available on this platform.';
}

/// Imports PDFs into notes (one at a time, M6). The PDF is copied unchanged into the new note
/// (a `pdf` block); each page gets the PDF page as background, rendered on demand by pdfium
/// (D8). Only page count and sizes are read, so the import takes as long as copying the file.
///
/// A password-protected PDF waits for its password ([PdfImportState.needsPassword], [retry]); the
/// note then stores the PDF without encryption, so it opens without asking again (R3-05,
/// decided 2026-12-02).
///
/// Runs in this provider instead of a widget, so the import keeps going while the user browses
/// folders or opens the settings. The file manager shows the state as a banner and blocks opening
/// notes and file operations while [running].
class PdfImportNotifier extends Notifier<PdfImportState?> {
  @override
  PdfImportState? build() => null;

  /// True while an import runs.
  bool get running => state?.running ?? false;

  /// How long the "imported" message stays.
  static const doneMessageTime = Duration(seconds: 4);

  Timer? _hideTimer;

  /// Starts importing the PDF at [pdfPath] into `name.bnf` (or `name (1).bnf`, …) next to it.
  /// Returns false (and does nothing) if an import is already running.
  bool start(String pdfPath) {
    if (running) return false;
    _hideTimer?.cancel();
    state = PdfImportState(name: p.basename(pdfPath), path: pdfPath);
    unawaited(_run(pdfPath, null));
    return true;
  }

  /// Continues an import waiting for its password.
  void retry(String password) {
    final current = state;
    if (current == null || !current.needsPassword) return;
    state = PdfImportState(name: current.name, path: current.path);
    unawaited(_run(current.path, password));
  }

  /// Hides a finished or failed import's message (or gives up on a password).
  void dismiss() {
    if (running) return;
    _hideTimer?.cancel();
    state = null;
  }

  Future<void> _run(String pdfPath, String? password) async {
    try {
      final defaultPage = ref.read(editorSetupProvider)[0].defaultPage;
      final settings = ref.read(settingsProvider);
      final notePath = settings.pdfImportAsImages
          ? await importPdfAsImages(pdfPath, password: password, defaultPage: defaultPage,
              pixelsPerPoint: settings.pdfPixelsPerPoint,
              onProgress: (done, total) => state = state!.copyWith(done: done, total: total))
          : await importPdf(pdfPath, password: password, defaultPage: defaultPage);
      state = state!.copyWith(finished: true, notePath: notePath);
      _hideTimer = Timer(doneMessageTime, dismiss);
    } on PdfError catch (e) {
      if (e.password) {
        state = PdfImportState(name: state!.name, path: pdfPath, needsPassword: true, wrongPassword: password != null);
      } else {
        print('pdf_import: failed: ${e.message}');
        state = state!.copyWith(error: e.message);
      }
    } catch (e, stack) {
      print('pdf_import: failed: $e\n$stack');
      state = state!.copyWith(error: e);
    }
  }
}

/// Creates a note next to the PDF at [pdfPath] holding the PDF and one page per PDF page, and
/// returns its path (null for a PDF without pages). The note appears only when it is complete.
/// Throws a [PdfError] (with `password` set if [password] is missing or wrong).
Future<String?> importPdf(String pdfPath, {String? password, PageModel? defaultPage}) async {
  if (!await Pdfium.ensureLoaded()) throw PdfUnsupportedException();
  final length = await File(pdfPath).length();
  final info = await pdfOpen(path: pdfPath, offset: 0, length: length, password: password);
  String? decrypted;
  String? temp;
  try {
    final sizes = info.pageSizes;
    final count = sizes.length ~/ 2;
    print('pdf_import: $pdfPath, $count pages, ${(length / 1e6).toStringAsFixed(1)} MB');
    if (count == 0) return null;

    final notePath = await _freeBnfPath(pdfPath);
    var source = pdfPath;
    if (password != null) {
      // Stored without encryption, so the note opens without the password.
      decrypted = '$notePath.pdf.tmp';
      await File(decrypted).writeAsBytes(await pdfSaveDecrypted(handle: info.handle), flush: true);
      source = decrypted;
    }

    // PDF page sizes are in points (1/72 inch); page units are millimetres.
    const mmPerPoint = 25.4 / 72;
    final blockID = IdGenerator.next();
    final pages = [
      for (var i = 0; i < count; i++)
        PageModel(pageWidth: sizes[2 * i] * mmPerPoint, pageHeight: sizes[2 * i + 1] * mmPerPoint,
            pdfBackground: PdfBackground(blockID: blockID, pageIndex: i)),
    ];
    final document = DocumentModel(
      pages: const [],
      defaultPage: defaultPage,
      author: '',
      title: p.basenameWithoutExtension(pdfPath),
      created: DateTime.now(),
      pageList: [for (final page in pages) page.pageID],
      pageHeights: [for (final page in pages) page.pageHeight],
      pageWidths: [for (final page in pages) page.pageWidth],
    );

    // Written under a temporary name and renamed when complete.
    temp = '$notePath.import.tmp';
    final repository = await BnfRepository.create(temp, metadata: document.toMetadata(), overwrite: true);
    try {
      final encoded = await encodePages(pages);
      await repository.write(pages: encoded.pages, pdfFiles: {blockID: source}, metadata: document.toMetadata());
    } finally {
      await repository.close();
    }
    await File(temp).rename(notePath);
    temp = null;
    return notePath;
  } finally {
    await pdfClose(handle: info.handle);
    if (decrypted != null) await _deleteIfExists(decrypted);
    if (temp != null) await _deleteIfExists(temp);
  }
}

/// The old import (before M6), as a developer setting for comparison: every page is rendered once
/// at [pixelsPerPoint] (longest side at most [maxImageSide] px) into a JPEG that becomes the page's
/// background image; the PDF itself is not stored. Pages are written one by one ([onProgress]),
/// the note is renamed into place when complete. Throws a [PdfError] like [importPdf].
Future<String?> importPdfAsImages(String pdfPath, {String? password, PageModel? defaultPage, required int pixelsPerPoint,
    void Function(int done, int total)? onProgress}) async {
  if (!await Pdfium.ensureLoaded()) throw PdfUnsupportedException();
  final info = await pdfOpen(path: pdfPath, offset: 0, length: await File(pdfPath).length(), password: password);
  String? temp;
  try {
    final sizes = info.pageSizes;
    final count = sizes.length ~/ 2;
    print('pdf_import: $pdfPath as images, $count pages, $pixelsPerPoint px per point');
    onProgress?.call(0, count);
    if (count == 0) return null;
    final notePath = await _freeBnfPath(pdfPath);
    temp = '$notePath.import.tmp';

    const mmPerPoint = 25.4 / 72;
    var document = DocumentModel(pages: const [], defaultPage: defaultPage, author: '', title: p.basenameWithoutExtension(pdfPath),
        created: DateTime.now(), pageList: const [], pageHeights: const [], pageWidths: const []);
    final repository = await BnfRepository.create(temp, metadata: document.toMetadata(), overwrite: true);
    try {
      for (var i = 0; i < count; i++) {
        final w = sizes[2 * i], h = sizes[2 * i + 1];
        final scale = math.min(pixelsPerPoint.toDouble(), maxImageSide / math.max(w, h));
        final jpeg = await pdfRenderJpeg(handle: info.handle, page: i, width: math.max(1, (w * scale).round()),
            height: math.max(1, (h * scale).round()), quality: 100);
        final width = w * mmPerPoint, height = h * mmPerPoint;
        final page = PageModel(pageWidth: width, pageHeight: height,
            backgroundImage: ImageModel(width: width, height: height, position: Offset.zero, rotation: 0, encodedBytes: jpeg));
        document = document.copyWith(
          pageList: [...document.pageList, page.pageID],
          pageHeights: [...document.pageHeights, height],
          pageWidths: [...document.pageWidths, width],
        );
        final encoded = await encodePages([page]);
        await repository.write(pages: encoded.pages, images: encoded.images, metadata: document.toMetadata());
        onProgress?.call(i + 1, count);
      }
    } finally {
      await repository.close();
    }
    await File(temp).rename(notePath);
    temp = null;
    return notePath;
  } finally {
    await pdfClose(handle: info.handle);
    if (temp != null) await _deleteIfExists(temp);
  }
}

/// Longest side of a page imported as an image, so it fits in a GPU texture.
const maxImageSide = 8192;

Future<void> _deleteIfExists(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // already gone
  }
}

/// Path for the note created from the PDF at [pdfPath]: same folder and name with a `.bnf`
/// extension. If that file exists, `name (1).bnf`, `name (2).bnf`, ... is used, so neither the
/// PDF nor an existing note is overwritten.
Future<String> _freeBnfPath(String pdfPath) async {
  final dir = p.dirname(pdfPath);
  final name = p.basenameWithoutExtension(pdfPath);
  String candidate = p.join(dir, '$name.bnf');
  for (int i = 1; await FileSystemEntity.type(candidate) != FileSystemEntityType.notFound; i++) {
    candidate = p.join(dir, '$name ($i).bnf');
  }
  return candidate;
}

final pdfImportProvider = NotifierProvider<PdfImportNotifier, PdfImportState?>(PdfImportNotifier.new);
