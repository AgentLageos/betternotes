import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show PlatformInt64;
import 'package:frognotes/src/rust/api/pdf.dart';

import '../data/document_store.dart';
import '../models/page/page_model.dart';

/// Loading pdfium (the library from `tool/fetch_pdfium.sh`, shipped with the app).
class Pdfium {
  /// Path to the library for tests on the host (the app finds it next to itself).
  static String? libraryPathOverride;

  static Future<bool>? _loaded;

  /// Where the platform build puts the library, or null where PDFs aren't supported yet.
  static String? get libraryPath {
    if (libraryPathOverride != null) return libraryPathOverride;
    final exeDir = p.dirname(Platform.resolvedExecutable);
    if (Platform.isAndroid) return 'libpdfium.so';         //from the APK's native libraries
    if (Platform.isLinux) return p.join(exeDir, 'lib', 'libpdfium.so');
    if (Platform.isWindows) return p.join(exeDir, 'pdfium.dll');
    // Embedded by the fn_renderer pod (Runner.app/Frameworks, Runner.app/Contents/Frameworks).
    if (Platform.isIOS) return p.join(exeDir, 'Frameworks', 'pdfium.framework', 'pdfium');
    if (Platform.isMacOS) return p.join(p.dirname(exeDir), 'Frameworks', 'pdfium.framework', 'pdfium');
    return null;
  }

  /// Loads pdfium once; false (and logged) if it can't be loaded on this platform.
  static Future<bool> ensureLoaded() => _loaded ??= () async {
        final path = libraryPath;
        if (path == null) return false;
        try {
          await pdfInit(libraryPath: path);
          return true;
        } on PdfError catch (e) {
          print('pdf_pages: pdfium not available: ${e.message}');
          return false;
        }
      }();
}

/// RGBA pixels from pdfium as a picture.
Future<ui.Image> imageFromRgba(Uint8List rgba, int width, int height) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final descriptor = ui.ImageDescriptor.raw(buffer, width: width, height: height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await descriptor.instantiateCodec();
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
  }
}

/// The embedded PDFs of one open document, opened in pdfium straight from the document's file.
///
/// A PDF is opened on first use. Compaction moves blocks within the file (and replaces the file),
/// so a PDF opened before a compaction is closed and opened again at its new place.
class PdfDocumentPdfs {
  PdfDocumentPdfs(this.store);

  final DocumentStore store;
  final Map<int, ({Future<PdfInfo?> info, int compactions})> _open = {};
  bool _closed = false;

  /// The pdfium handle of PDF block [blockID], or null if it isn't in the file or can't be read.
  Future<PlatformInt64?> _handle(int blockID) async {
    if (_closed || store.isClosed || !await Pdfium.ensureLoaded()) return null;
    final compactions = store.repository.compactions;
    final current = _open[blockID];
    if (current != null && current.compactions == compactions) return (await current.info)?.handle;
    if (current != null) unawaited(_closeInfo(current.info));
    final data = store.repository.pdfData(blockID);
    if (data == null) return null;
    final info = pdfOpen(path: store.path, offset: data.offset, length: data.length).then<PdfInfo?>((i) => i, onError: (Object e) {
      print('pdf_pages: opening PDF $blockID of ${store.path} failed: $e');
      return null;
    });
    _open[blockID] = (info: info, compactions: compactions);
    return (await info)?.handle;
  }

  static Future<void> _closeInfo(Future<PdfInfo?> info) async {
    final opened = await info;
    if (opened != null) await pdfClose(handle: opened.handle);
  }

  /// Renders the part [x], [y], [width] × [height] px of the PDF page of [background] scaled to
  /// [pageWidth] × [pageHeight] px. Null if the PDF is unavailable or the document closed.
  Future<ui.Image?> render(PdfBackground background, {required int pageWidth, required int pageHeight,
      required int x, required int y, required int width, required int height}) async {
    final handle = await _handle(background.blockID);
    if (handle == null || _closed) return null;
    try {
      final rgba = await pdfRender(handle: handle, page: background.pageIndex, pageWidth: pageWidth, pageHeight: pageHeight,
          x: x, y: y, width: width, height: height);
      if (_closed) return null;
      return await imageFromRgba(rgba, width, height);
    } on PdfError catch (e) {
      print('pdf_pages: rendering page ${background.pageIndex + 1} of PDF ${background.blockID} failed: ${e.message}');
      return null;
    }
  }

  /// Closes the PDFs (the document is closed).
  Future<void> close() async {
    _closed = true;
    final open = [..._open.values];
    _open.clear();
    for (final entry in open) {
      await _closeInfo(entry.info);
    }
  }
}

/// The open documents' PDFs, by docID.
class PdfDocuments {
  static final Map<int, PdfDocumentPdfs> _documents = {};

  static PdfDocumentPdfs of(int docID, DocumentStore store) => _documents[docID] ??= PdfDocumentPdfs(store);

  /// Called when document [docID] is closed.
  static Future<void> close(int docID) async => _documents.remove(docID)?.close();
}

/// The editor's zoom and scroll, for pages that render more detail when zoomed in.
class EditorViewport extends InheritedWidget {
  const EditorViewport({super.key, required this.transform, required super.child});

  /// Notifies on every zoom or scroll change.
  final Listenable transform;

  static Listenable? of(BuildContext context) => context.getInheritedWidgetOfExactType<EditorViewport>()?.transform;

  @override
  bool updateShouldNotify(EditorViewport oldWidget) => !identical(transform, oldWidget.transform);
}

/// What a page shows of its PDF background: a [base] picture of the whole page, sharp at fit-width
/// zoom, and while zoomed in a [detail] picture of the visible part at the screen's resolution.
/// Notifies when either changes; owned (and disposed) by the page's widget.
class PdfPageImages extends ChangeNotifier {
  PdfPageImages({required this.pdfs, required this.background, required this.pageSize});

  final PdfDocumentPdfs pdfs;
  final PdfBackground background;
  /// Page size in mm.
  final Size pageSize;

  ui.Image? base;
  double _basePxPerMm = 0;

  ui.Image? detail;
  /// Where [detail] goes on the page (mm).
  Rect detailRect = Rect.zero;
  double _detailPxPerMm = 0;

  bool _disposed = false;

  /// Longest side of a picture, so it fits in a GPU texture.
  static const int maxSide = 8192;
  /// Pixels of the base picture at most (16 M: ~64 MB).
  static const int maxBasePixels = 16 << 20;
  /// Detail is rendered once the screen shows the page this much sharper than [base].
  static const double detailThreshold = 1.2;

  /// Renders the base picture for [pxPerMm] (if it isn't rendered at that resolution already).
  Future<void> ensureBase(double pxPerMm) async {
    var scale = pxPerMm;
    final w = pageSize.width, h = pageSize.height;
    scale = math.min(scale, maxSide / math.max(w, h));
    scale = math.min(scale, math.sqrt(maxBasePixels / (w * h)));
    if (base != null && (scale - _basePxPerMm).abs() < 0.01 * scale) return;
    _basePxPerMm = scale;
    final width = math.max(1, (w * scale).round()), height = math.max(1, (h * scale).round());
    final image = await pdfs.render(background, pageWidth: width, pageHeight: height, x: 0, y: 0, width: width, height: height);
    if (_disposed || _basePxPerMm != scale) {
      image?.dispose();
      return;
    }
    if (image == null) return;
    base?.dispose();
    base = image;
    notifyListeners();
  }

  bool _rendering = false;
  ({Rect visible, double pxPerMm})? _wanted;

  /// Shows [visible] (part of the page, mm) at [pxPerMm] device pixels per mm: renders detail if
  /// that is notably sharper than the base picture, else drops the detail.
  void showDetail(Rect visible, double pxPerMm) {
    if (_disposed) return;
    if (visible.isEmpty || pxPerMm <= _basePxPerMm * detailThreshold) {
      _wanted = null;
      if (detail != null) {
        detail!.dispose();
        detail = null;
        notifyListeners();
      }
      return;
    }
    final covered = detail != null && (_detailPxPerMm - pxPerMm).abs() < 0.01 * pxPerMm &&
        detailRect.inflate(0.01).contains(visible.topLeft) && detailRect.inflate(0.01).contains(visible.bottomRight);
    if (covered) {
      _wanted = null;
      return;
    }
    _wanted = (visible: visible, pxPerMm: pxPerMm);
    if (!_rendering) unawaited(_renderDetail());
  }

  /// Renders the latest wanted detail; one render at a time, newer requests replace waiting ones.
  Future<void> _renderDetail() async {
    _rendering = true;
    try {
      while (_wanted != null && !_disposed) {
        final (:visible, :pxPerMm) = _wanted!;
        _wanted = null;
        final pageWidth = (pageSize.width * pxPerMm).round(), pageHeight = (pageSize.height * pxPerMm).round();
        final int x = (visible.left * pxPerMm).floor().clamp(0, pageWidth - 1);
        final int y = (visible.top * pxPerMm).floor().clamp(0, pageHeight - 1);
        final int width = ((visible.right * pxPerMm).ceil() - x).clamp(1, math.min(maxSide, pageWidth - x));
        final int height = ((visible.bottom * pxPerMm).ceil() - y).clamp(1, math.min(maxSide, pageHeight - y));
        final image = await pdfs.render(background, pageWidth: pageWidth, pageHeight: pageHeight,
            x: x, y: y, width: width, height: height);
        if (_disposed) {
          image?.dispose();
          return;
        }
        if (image == null) continue;
        detail?.dispose();
        detail = image;
        _detailPxPerMm = pxPerMm;
        detailRect = Rect.fromLTWH(x / pxPerMm, y / pxPerMm, width / pxPerMm, height / pxPerMm);
        notifyListeners();
      }
    } finally {
      _rendering = false;
    }
  }

  /// Draws the PDF page into the page rectangle (page coordinates, mm).
  void paint(Canvas canvas) {
    final pageRect = Offset.zero & pageSize;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final base = this.base;
    if (base != null) {
      canvas.drawImageRect(base, Rect.fromLTWH(0, 0, base.width.toDouble(), base.height.toDouble()), pageRect, paint);
    }
    final detail = this.detail;
    if (detail != null) {
      canvas.drawImageRect(detail, Rect.fromLTWH(0, 0, detail.width.toDouble(), detail.height.toDouble()), detailRect, paint);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    base?.dispose();
    detail?.dispose();
    base = null;
    detail = null;
    super.dispose();
  }
}
