import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/bnf/bnf_repository.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/data/document_store.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/rendering/pdf_pages.dart';
import 'package:frognotes/features/file_manager/providers/pdf_import_notifier.dart';
import 'package:frognotes/src/rust/api/pdf.dart';
import 'package:frognotes/src/rust/frb_generated.dart';
import 'package:path/path.dart' as p;

/// PDF import and rendering with the real pdfium (M6).
///
/// Needs the release build of the Rust library (`cargo build --release` in `rust/`) and the Linux
/// pdfium from `tool/fetch_pdfium.sh`; skipped without pdfium.
void main() {
  final pdfium = p.join(Directory.current.path, 'third_party', 'pdfium', 'linux-x64', 'libpdfium.so');
  final skip = !Platform.isLinux || !File(pdfium).existsSync() ? 'needs tool/fetch_pdfium.sh linux' : null;
  late Directory dir;

  setUpAll(() async {
    if (skip != null) return;
    await RustLib.init();
    Pdfium.libraryPathOverride = pdfium;
  });

  setUp(() async => dir = await Directory.systemTemp.createTemp('pdf_import_test'));
  tearDown(() async => dir.delete(recursive: true));

  Future<String> fixture(String name) async {
    final path = p.join(dir.path, name);
    await File(p.join('test', 'fixtures', name)).copy(path);
    return path;
  }

  Future<List<PageModel>> pagesOf(DocumentStore store) =>
      store.loadPages([for (final id in store.metadata['pageList'] as List) (id as num).toInt()]);

  /// RGBA of the pixel at [x], [y] (fractions of the size) of [image].
  Future<List<int>> pixel(ui.Image image, double x, double y) async {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final offset = ((y * image.height).floor() * image.width + (x * image.width).floor()) * 4;
    return [for (var i = 0; i < 4; i++) bytes.getUint8(offset + i)];
  }

  /// Renders the whole PDF page of [page] at 0.5 px per mm.
  Future<ui.Image> render(PdfDocumentPdfs pdfs, PageModel page) async {
    final width = (page.pageWidth / 2).round(), height = (page.pageHeight / 2).round();
    final image = await pdfs.render(page.pdfBackground!, pageWidth: width, pageHeight: height, x: 0, y: 0, width: width, height: height);
    expect(image, isNotNull);
    return image!;
  }

  test('a PDF becomes a note: the PDF stored once, one page per PDF page in its size', () async {
    final notePath = (await importPdf(await fixture('two_pages.pdf')))!;
    expect(p.basename(notePath), 'two_pages.bnf');
    expect(dir.listSync().map((e) => p.basename(e.path)).toSet(), {'two_pages.pdf', 'two_pages.bnf'}, reason: 'no temp files left');

    final store = await DocumentStore.open(notePath);
    try {
      expect(store.repository.pdfIDs, hasLength(1));
      final pdfLength = store.repository.pdfData(store.repository.pdfIDs.single)!.length;
      expect(pdfLength, File(p.join('test', 'fixtures', 'two_pages.pdf')).lengthSync(), reason: 'the PDF unchanged');

      final pages = await pagesOf(store);
      expect(pages, hasLength(2));
      expect(pages[0].pageWidth, closeTo(210, 0.5)); //A4 portrait
      expect(pages[0].pageHeight, closeTo(297, 0.5));
      expect(pages[1].pageWidth, closeTo(297, 0.5)); //landscape
      expect(pages[1].pageHeight, closeTo(210, 0.5));
      expect([for (final page in pages) page.pdfBackground!.pageIndex], [0, 1]);
      expect(store.metadata['pageHeights'], [for (final page in pages) page.pageHeight]);

      {
        final pdfs = PdfDocumentPdfs(store);
        final first = await render(pdfs, pages[0]);
        expect(await pixel(first, 0.02, 0.99), [0, 0, 0, 255], reason: 'black square in the lower left');
        expect(await pixel(first, 0.9, 0.5), [255, 255, 255, 255]);
        expect(await pixel(await render(pdfs, pages[1]), 0.5, 0.5), [255, 0, 0, 255], reason: 'red page');

        // Compaction moves the PDF block; it is opened again at its new place.
        await store.repository.write(pages: [], metadata: {...store.metadata, 'title': 'changed'});
        await store.repository.compact();
        expect(await pixel(await render(pdfs, pages[1]), 0.5, 0.5), [255, 0, 0, 255]);
        await pdfs.close();
      }
    } finally {
      await store.close(const {});
    }
    // Closing without pages: the PDF no page uses is dropped.
    final reopened = await BnfRepository.open(notePath);
    expect(reopened.pdfIDs, isEmpty);
    await reopened.close();
  });

  test('a password-protected PDF needs its password and is stored without encryption', () async {
    final pdf = await fixture('two_pages_protected.pdf');
    await expectLater(importPdf(pdf), throwsA(isA<PdfError>().having((e) => e.password, 'password', isTrue)));
    await expectLater(importPdf(pdf, password: 'wrong'), throwsA(isA<PdfError>().having((e) => e.password, 'password', isTrue)));
    expect(dir.listSync(), hasLength(1), reason: 'nothing created');

    final notePath = (await importPdf(pdf, password: 'secret'))!;
    final store = await DocumentStore.open(notePath);
    try {
      final data = store.repository.pdfData(store.repository.pdfIDs.single)!;
      final opened = await pdfOpen(path: notePath, offset: data.offset, length: data.length); //no password
      expect(await pdfIsEncrypted(handle: opened.handle), isFalse);
      await pdfClose(handle: opened.handle);
      final pages = await pagesOf(store);
      {
        final pdfs = PdfDocumentPdfs(store);
        expect(await pixel(await render(pdfs, pages[1]), 0.5, 0.5), [255, 0, 0, 255]);
        await pdfs.close();
      }
    } finally {
      await store.close(const {});
    }
  });

  test('the old import (developer setting) renders each page into a JPEG background, no PDF stored', () async {
    final progress = <(int, int)>[];
    final notePath = (await importPdfAsImages(await fixture('two_pages.pdf'), pixelsPerPoint: 1,
        onProgress: (done, total) => progress.add((done, total))))!;
    expect(progress, [(0, 2), (1, 2), (2, 2)]);
    expect(dir.listSync().map((e) => p.basename(e.path)).toSet(), {'two_pages.pdf', 'two_pages.bnf'});

    final store = await DocumentStore.open(notePath);
    try {
      expect(store.repository.pdfIDs, isEmpty);
      final pages = await pagesOf(store);
      expect(pages, hasLength(2));
      expect(pages[1].pageWidth, closeTo(297, 0.5));
      for (final page in pages) {
        expect(page.pdfBackground, isNull);
        final image = page.backgroundImage!;
        expect(image.bytes.sublist(0, 3), [0xFF, 0xD8, 0xFF], reason: 'JPEG');
        expect((image.width, image.height), (page.pageWidth, page.pageHeight));
      }
    } finally {
      await store.close(const {});
    }
  });

  test('encoding keeps the PDF background and lists the PDF block for compaction', () async {
    final page = PageModel(pageWidth: 100, pageHeight: 50, pdfBackground: const PdfBackground(blockID: 77, pageIndex: 3));
    final encoded = await encodePages([page]);
    expect(encoded.pages.single.blockIDs, [77]);
    final decoded = PageModel.decodeWithoutImages(encoded.pages.single.data).page;
    expect(decoded.pdfBackground, const PdfBackground(blockID: 77, pageIndex: 3));
    expect(decoded.backgroundImage, isNull);
  });
}
