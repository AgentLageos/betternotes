import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:frognotes/core/bnf/bnf_repository.dart';
import 'package:frognotes/core/utils/draw_strokes.dart';
import 'package:frognotes/src/rust/api/pdf.dart';

import '../../editor/models/page/page_model.dart';
import '../../editor/models/page/stroke.dart';
import '../../editor/rendering/pdf_pages.dart' show Pdfium, imageFromRgba;
import '../../settings/models/settings.dart' show ThumbnailPage;

/// Thumbnails of notes (`.bnf`, one page) and PDF files (first page) for the file manager.
///
/// A thumbnail is drawn from the file itself, without opening the document: the page is decoded
/// and painted in a simplified way (page colour, PDF background, line pattern, images, text and
/// ink; no pencil grain). Thumbnails are kept in memory (a few, least recently used dropped) and
/// as PNG files in the app's cache folder, named after the file's path, size and modification time,
/// so a note that was saved gets a new thumbnail and the old one is deleted.
///
/// Rendering runs one file at a time; requests nobody wants any more are skipped. A note that is
/// open in a tab is never read here (its file may be written meanwhile): it shows the thumbnail
/// from before it was opened, if there is one.
class DocumentThumbnails {
  DocumentThumbnails({Future<Directory?> Function()? cacheDirectory})
      : _cacheDirectory = cacheDirectory ?? _defaultCacheDirectory;

  /// Width of a thumbnail in pixels; the height follows from the page (at most [maxHeight]).
  static const int width = 360;
  static const int maxHeight = 720;
  /// Thumbnails kept decoded in memory.
  static const int memoryEntries = 120;

  final Future<Directory?> Function() _cacheDirectory;
  late final Future<Directory?> _dir = _cacheDirectory().catchError((Object e) {
    print('document_thumbnails: no cache folder: $e');
    return null;
  });

  /// Least recently used first. A null image: the file has no thumbnail (unreadable, no pages).
  final Map<String, ui.Image?> _memory = {};
  final List<_Request> _queue = [];
  bool _running = false;

  static Future<Directory?> _defaultCacheDirectory() async {
    final dir = Directory(p.join((await getApplicationCacheDirectory()).path, 'thumbnails'));
    await dir.create(recursive: true);
    return dir;
  }

  static bool supports(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.bnf') || lower.endsWith('.pdf');
  }

  /// The thumbnail of the file at [path], or null if there is none. The caller owns the returned
  /// image (a clone) and disposes it. [isOpen]: the note is open in a tab, so it isn't read now.
  /// [wanted] is asked before the file is rendered; false skips it (the result is null then).
  Future<ui.Image?> thumbnail(String path, {required ThumbnailPage page, bool isOpen = false, bool Function()? wanted}) async {
    final FileStat stat;
    try {
      stat = await File(path).stat();
    } catch (_) {
      return null;
    }
    if (stat.type != FileSystemEntityType.file) return null;
    final key = _key(path, stat, page);
    if (_memory.containsKey(key)) {
      final image = _memory.remove(key);
      _memory[key] = image;
      return image?.clone();
    }

    final fromDisk = await _readDisk(path, key);
    if (fromDisk != null) {
      _remember(key, fromDisk);
      return fromDisk.clone();
    }
    // An older version is not remembered under this key: it doesn't show this state of the file.
    if (isOpen) return _readDisk(path, key, anyVersion: true);

    final request = _Request(path, page, key, wanted ?? () => true);
    _queue.add(request);
    unawaited(_pump());
    final image = await request.completer.future;
    return image?.clone();
  }

  /// Drops everything kept in memory (the disk cache stays).
  void clearMemory() {
    for (final image in _memory.values) {
      image?.dispose();
    }
    _memory.clear();
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (_queue.isNotEmpty) {
        // The newest request first: it is what the list shows now.
        final request = _queue.removeLast();
        if (_memory.containsKey(request.key)) {
          request.completer.complete(_memory[request.key]);
          continue;
        }
        if (!request.wanted()) {
          request.completer.complete(null);
          continue;
        }
        ui.Image? image;
        try {
          image = await _render(request.path, request.page);
        } catch (e) {
          print('document_thumbnails: ${request.path}: $e');
        }
        _remember(request.key, image);
        if (image != null) unawaited(_writeDisk(request.path, request.key, image));
        request.completer.complete(image);
      }
    } finally {
      _running = false;
    }
  }

  void _remember(String key, ui.Image? image) {
    _memory.remove(key)?.dispose();
    _memory[key] = image;
    while (_memory.length > memoryEntries) {
      final oldest = _memory.keys.first;
      _memory.remove(oldest)?.dispose();
    }
  }

  static String _key(String path, FileStat stat, ThumbnailPage page) =>
      '${p.canonicalize(path)}|${stat.size}|${stat.modified.microsecondsSinceEpoch}|${page.name}';

  /// 64-bit FNV-1a of [text] as hex.
  static String _hash(String text) {
    var hash = 0xcbf29ce484222325;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }

  static String _pathPrefix(String path) => '${_hash(p.canonicalize(path))}-';

  /// Cache files: `<hash of the path>-<hash of the key>.png`.
  static String _fileName(String path, String key) => '${_pathPrefix(path)}${_hash(key)}.png';

  /// The cached thumbnail for [key]; with [anyVersion] any cached thumbnail of [path] (newest).
  Future<ui.Image?> _readDisk(String path, String key, {bool anyVersion = false}) async {
    final dir = await _dir;
    if (dir == null) return null;
    try {
      var file = File(p.join(dir.path, _fileName(path, key)));
      if (!await file.exists()) {
        if (!anyVersion) return null;
        final prefix = _pathPrefix(path);
        final candidates = [
          for (final entity in dir.listSync())
            if (entity is File && p.basename(entity.path).startsWith(prefix)) entity,
        ];
        if (candidates.isEmpty) return null;
        candidates.sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
        file = candidates.first;
      }
      final codec = await ui.instantiateImageCodec(await file.readAsBytes());
      try {
        return (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
    } catch (e) {
      print('document_thumbnails: reading the cached thumbnail of $path failed: $e');
      return null;
    }
  }

  /// Stores [image] for [key] and deletes older thumbnails of [path].
  Future<void> _writeDisk(String path, String key, ui.Image image) async {
    final dir = await _dir;
    if (dir == null) return;
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      final name = _fileName(path, key);
      final prefix = _pathPrefix(path);
      for (final entity in dir.listSync()) {
        final other = p.basename(entity.path);
        if (entity is File && other.startsWith(prefix) && other != name) await entity.delete();
      }
      final target = File(p.join(dir.path, name));
      final temp = File('${target.path}.tmp');
      await temp.writeAsBytes(png.buffer.asUint8List(), flush: true);
      await temp.rename(target.path);
    } catch (e) {
      print('document_thumbnails: caching the thumbnail of $path failed: $e');
    }
  }

  Future<ui.Image?> _render(String path, ThumbnailPage page) =>
      path.toLowerCase().endsWith('.pdf') ? _renderPdfFile(path) : _renderNote(path, page);

  /// First page of a PDF file.
  Future<ui.Image?> _renderPdfFile(String path) async {
    if (!await Pdfium.ensureLoaded()) return null;
    final length = await File(path).length();
    final info = await pdfOpen(path: path, offset: 0, length: length);
    try {
      if (info.pageSizes.length < 2) return null;
      final size = _size(info.pageSizes[0], info.pageSizes[1]);
      final rgba = await pdfRender(handle: info.handle, page: 0, pageWidth: size.width, pageHeight: size.height,
          x: 0, y: 0, width: size.width, height: size.height);
      return await imageFromRgba(rgba, size.width, size.height);
    } finally {
      await pdfClose(handle: info.handle);
    }
  }

  /// Thumbnail size in pixels for a page of [pageWidth] × [pageHeight] (any unit).
  static ({int width, int height, double scale}) _size(double pageWidth, double pageHeight) {
    final scale = math.min(width / pageWidth, maxHeight / pageHeight);
    return (
      width: math.max(1, (pageWidth * scale).round()),
      height: math.max(1, (pageHeight * scale).round()),
      scale: scale,
    );
  }

  /// The first or last page of a note.
  Future<ui.Image?> _renderNote(String path, ThumbnailPage which) async {
    final repository = await BnfRepository.open(path);
    try {
      final pageList = [for (final id in (repository.metadata['pageList'] as List? ?? const [])) (id as num).toInt()]
          .where(repository.hasPage)
          .toList();
      if (pageList.isEmpty) return null;
      final pageID = which == ThumbnailPage.last ? pageList.last : pageList.first;
      final record = await repository.readPage(pageID);
      if (record == null) return null;
      final decoded = await compute(PageModel.decodeWithoutImages, record.data, debugLabel: 'thumbnail');
      final page = await PageModel.withImages(decoded, repository.readImage);
      return await _paintPage(repository, page);
    } finally {
      await repository.close();
    }
  }

  Future<ui.Image?> _paintPage(BnfRepository repository, PageModel page) async {
    if (page.pageWidth <= 0 || page.pageHeight <= 0) return null;
    final size = _size(page.pageWidth, page.pageHeight);
    final scale = size.scale;

    // Pictures first (async), then everything is drawn in one go.
    ui.Image? pdf;
    final background = page.pdfBackground;
    if (background != null) pdf = await _renderEmbeddedPdf(repository, background, size.width, size.height);
    final pictures = <({ui.Image image, Rect rect, double rotation})>[];
    for (final image in [?page.backgroundImage, ...page.images]) {
      try {
        final codec = await ui.instantiateImageCodec(image.bytes,
            targetWidth: math.max(1, (image.width * scale).ceil()), targetHeight: math.max(1, (image.height * scale).ceil()));
        final frame = await codec.getNextFrame();
        codec.dispose();
        pictures.add((image: frame.image, rect: image.position & Size(image.width, image.height), rotation: image.rotation));
      } catch (e) {
        print('document_thumbnails: an image of page ${page.pageID} could not be decoded: $e');
      }
    }

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(scale);
    final pageRect = Offset.zero & Size(page.pageWidth, page.pageHeight);
    canvas.drawRect(pageRect, Paint()..color = page.pageColor);
    if (pdf != null) {
      canvas.drawImageRect(pdf, Offset.zero & Size(pdf.width.toDouble(), pdf.height.toDouble()), pageRect,
          Paint()..filterQuality = FilterQuality.medium);
    }
    drawStrokes(canvas, page.backgroundStrokes, 1, 0);
    for (final picture in pictures) {
      final center = picture.rect.center;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(picture.rotation);
      canvas.translate(-center.dx, -center.dy);
      canvas.drawImageRect(picture.image,
          Offset.zero & Size(picture.image.width.toDouble(), picture.image.height.toDouble()), picture.rect,
          Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
    }
    // Markers under the text, text under the ink, as in the editor.
    drawStrokes(canvas, [for (final s in page.strokes) if (s.ink == StrokeInk.marker) s], 1, 0);
    for (final text in page.texts) {
      text.paint(canvas);
    }
    drawStrokes(canvas, [for (final s in page.strokes) if (s.ink != StrokeInk.marker) s], 1, 0);

    final picture = recorder.endRecording();
    try {
      return await picture.toImage(size.width, size.height);
    } finally {
      picture.dispose();
      pdf?.dispose();
      for (final p in pictures) {
        p.image.dispose();
      }
    }
  }

  Future<ui.Image?> _renderEmbeddedPdf(BnfRepository repository, PdfBackground background, int width, int height) async {
    final data = repository.pdfData(background.blockID);
    if (data == null || !await Pdfium.ensureLoaded()) return null;
    try {
      final info = await pdfOpen(path: repository.path, offset: data.offset,
          length: data.length);
      try {
        final rgba = await pdfRender(handle: info.handle, page: background.pageIndex, pageWidth: width, pageHeight: height,
            x: 0, y: 0, width: width, height: height);
        return await imageFromRgba(rgba, width, height);
      } finally {
        await pdfClose(handle: info.handle);
      }
    } catch (e) {
      print('document_thumbnails: PDF background of ${repository.path}: $e');
      return null;
    }
  }
}

class _Request {
  _Request(this.path, this.page, this.key, this.wanted);

  final String path;
  final ThumbnailPage page;
  final String key;
  final bool Function() wanted;
  final Completer<ui.Image?> completer = Completer();
}

final documentThumbnailsProvider = Provider<DocumentThumbnails>((ref) {
  final thumbnails = DocumentThumbnails();
  ref.onDispose(thumbnails.clearMemory);
  return thumbnails;
});

