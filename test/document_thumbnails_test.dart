import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/file_manager/thumbnails/document_thumbnails.dart';
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;
  late Directory cache;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('document_thumbnails_test');
    cache = await Directory(p.join(dir.path, 'cache')).create();
  });
  tearDown(() async => dir.delete(recursive: true));

  /// A note with a blue first page (black stroke) and a red last page.
  Future<String> note() async {
    final path = p.join(dir.path, 'note.bnf');
    final stroke = Stroke(color: Colors.black, width: 4, points: [
      PointModel(pos: const Offset(20, 20), width: 4),
      PointModel(pos: const Offset(180, 20), width: 4),
    ]).frozen();
    final first = PageModel(pageWidth: 210, pageHeight: 297, pageColor: const Color(0xFF0000FF), strokes: [stroke]);
    final last = PageModel(pageWidth: 210, pageHeight: 297, pageColor: const Color(0xFFFF0000));
    final doc = DocumentModel(pages: [first, last], created: DateTime(2026), author: 'a', title: 't',
        pageList: [first.pageID, last.pageID], pageHeights: [297, 297]);
    await (await createDocumentFile(path, doc)).close();
    return path;
  }

  Future<Color> pixel(ui.Image image, int x, int y) async {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final i = (y * image.width + x) * 4;
    return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
  }

  testWidgets('renders the first or last page, caches it on disk and renders again after a change', (tester) async {
    await tester.runAsync(() async {
      final path = await note();
      final thumbnails = DocumentThumbnails(cacheDirectory: () async => cache);

      final first = (await thumbnails.thumbnail(path, page: ThumbnailPage.first))!;
      expect(first.width, DocumentThumbnails.width);
      expect(first.height, (DocumentThumbnails.width * 297 / 210).round());
      expect(await pixel(first, first.width ~/ 2, first.height ~/ 2), const Color(0xFF0000FF));
      expect((await pixel(first, first.width ~/ 2, (20 * first.width / 210).round())).toARGB32(), 0xFF000000);  //the stroke
      first.dispose();

      final last = (await thumbnails.thumbnail(path, page: ThumbnailPage.last))!;
      expect(await pixel(last, 10, 10), const Color(0xFFFF0000));
      last.dispose();

      // Cached: one file per note (the newest thumbnail replaces older ones).
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(cache.listSync().where((f) => f.path.endsWith('.png')), hasLength(1));

      // A fresh instance (app restart) reads the cache; a note open in a tab uses any cached version.
      final restarted = DocumentThumbnails(cacheDirectory: () async => cache);
      await File(path).setLastModified(DateTime(2030));
      final open = (await restarted.thumbnail(path, page: ThumbnailPage.first, isOpen: true))!;
      expect(await pixel(open, 10, 10), const Color(0xFFFF0000));     //the last page's, cached last
      open.dispose();

      // Closed again: the changed file is rendered anew.
      final fresh = (await restarted.thumbnail(path, page: ThumbnailPage.first))!;
      expect(await pixel(fresh, 10, 10), const Color(0xFF0000FF));
      fresh.dispose();
    });
  });

  testWidgets('an invalid note has no thumbnail', (tester) async {
    await tester.runAsync(() async {
      final path = p.join(dir.path, 'broken.bnf');
      await File(path).writeAsBytes([0]);
      final thumbnails = DocumentThumbnails(cacheDirectory: () async => cache);
      expect(await thumbnails.thumbnail(path, page: ThumbnailPage.first), isNull);
    });
  });
}
