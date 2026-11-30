import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/image_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/rendering/decoded_images.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:path/path.dart' as p;

/// PNG of a 10 × 10 picture (400 bytes decoded); [shade] makes the bytes (and the picture) differ.
Future<Uint8List> png(int shade) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 10, 10), Paint()..color = Color.fromARGB(255, shade, 0, 0));
  final image = await recorder.endRecording().toImage(10, 10);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

ImageModel model(Uint8List bytes) =>
    ImageModel(width: 10, height: 10, position: Offset.zero, rotation: 0, encodedBytes: bytes);

/// Waits (real time) until [done], at most 2 s.
Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  testWidgets('pinned pictures are decoded ahead and kept; the reserve frees the oldest', (tester) async {
    await tester.runAsync(() async {
      final cache = DecodedImages(reserveBytes: 1000);         //2 pictures of 400 bytes
      var notified = 0;
      cache.addListener(() => notified++);
      final images = [for (var i = 0; i < 5; i++) model(await png(10 + i))];

      cache.pin('doc', images);
      await until(() => images.every(cache.isDecoded));
      expect(images.every(cache.isDecoded), isTrue, reason: 'pinned pictures are decoded without being asked for');
      expect(notified, greaterThan(0));
      expect(cache.usedBytes, (pinned: 2000, reserve: 0));
      expect(cache.image(images[0]), isNotNull);

      // Use order (oldest first): 1, 2, 3, 4, 0. Unpinned, only the 2 most recently used stay.
      for (final i in [1, 2, 3, 4, 0]) {
        cache.image(images[i]);
      }
      cache.unpin('doc');
      expect(cache.usedBytes.pinned, 0);
      expect(cache.usedBytes.reserve, lessThanOrEqualTo(1000));
      expect([for (final image in images) cache.isDecoded(image)], [true, false, false, false, true]);
    });
  });

  testWidgets('a picture another owner still pins is kept; copies share one picture', (tester) async {
    await tester.runAsync(() async {
      final cache = DecodedImages(reserveBytes: 0);
      final a = model(await png(1));
      final b = model(await png(2));
      cache.pin('tab 1', [a, b]);
      cache.pin('tab 2', [a.copy().copyWith(width: 99)]);       //same picture, other placement
      await until(() => cache.isDecoded(a) && cache.isDecoded(b));

      cache.pin('tab 1', const []);
      cache.image(a);                                           //most recently used: always kept
      cache.pin('tab 3', const []);                             //nothing changes, no trim needed
      expect(cache.isDecoded(a), isTrue);
      expect(cache.isPinned(a), isTrue);
      expect(cache.isPinned(b), isFalse);
      expect(cache.usedBytes.pinned, 400);

      cache.unpin('tab 2');
      cache.image(b);                                           //now b is the most recent one
      cache.pin('x', const []);
      cache.unpin('x');
      expect(cache.isPinned(a), isFalse);
    });
  });

  testWidgets('release frees the owner\'s pictures, also those already in the reserve', (tester) async {
    await tester.runAsync(() async {
      final cache = DecodedImages(reserveBytes: 1 << 20);
      final a = model(await png(1));
      final b = model(await png(2));
      final shared = model(await png(3));
      cache.pin('doc 1', [a, shared]);
      cache.pin('doc 2', [shared]);
      await until(() => cache.isDecoded(a) && cache.isDecoded(shared));
      cache.pin('doc 1', [b]);                                  //a scrolled away: in the reserve
      await until(() => cache.isDecoded(b));
      expect(cache.isDecoded(a), isTrue);

      cache.release('doc 1');
      expect(cache.isDecoded(a), isFalse);
      expect(cache.isDecoded(b), isFalse);
      expect(cache.isDecoded(shared), isTrue, reason: 'doc 2 still pins it');
      expect(cache.usedBytes, (pinned: 400, reserve: 0));
    });
  });

  testWidgets('a picture that can not be decoded gives null and is not tried again', (tester) async {
    await tester.runAsync(() async {
      final cache = DecodedImages();
      final broken = model(Uint8List.fromList([1, 2, 3, 4]));
      expect(cache.image(broken), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(cache.image(broken), isNull);
      expect(cache.isDecoded(broken), isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('open document', () {
    late Directory dir;
    late ProviderContainer container;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('decoded_images_test');
      container = ProviderContainer();
      container.read(meshRendererEnabledProvider.notifier).set(false);
    });

    tearDown(() async {
      container.dispose();
      await dir.delete(recursive: true);
    });

    testWidgets('pins the images of its loaded pages only, and nothing once closed', (tester) async {
      await tester.runAsync(() async {
        final pages = [
          for (var i = 0; i < 8; i++)
            PageModel(pageWidth: 100, pageHeight: 100,
                backgroundImage: model(await png(100 + i)), images: [model(await png(200 + i))]),
        ];
        final path = p.join(dir.path, 'doc.bnf');
        await (await createDocumentFile(path, DocumentModel(
          pages: pages, created: DateTime(2026), author: 'a', title: 't',
          pageList: [for (final page in pages) page.pageID],
          pageHeights: [for (final page in pages) page.pageHeight],
          pageWidths: [for (final page in pages) page.pageWidth],
        ))).close();

        final docID = (await container.read(openDocumentsProvider.notifier).open(path))!;
        final notifier = container.read(documentProvider(docID).notifier);
        await notifier.loadWindowPages();
        final cache = DecodedImages.instance;
        bool pinned(int i) => cache.isPinned(pages[i].backgroundImage!) && cache.isPinned(pages[i].images.single);

        expect([for (var i = 0; i < 8; i++) pinned(i)], [true, true, false, false, false, false, false, false]);

        await notifier.setCurrentPageIndex(5);
        await until(() => pinned(4) && pinned(5) && pinned(6));
        expect([for (var i = 0; i < 8; i++) pinned(i)], [false, false, false, false, true, true, true, false]);
        await until(() => cache.isDecoded(pages[5].backgroundImage!));
        expect(cache.isDecoded(pages[5].backgroundImage!), isTrue);

        await container.read(openDocumentsProvider.notifier).close(docID);
        expect([for (var i = 0; i < 8; i++) pinned(i)], everyElement(isFalse));
        expect([for (final page in pages) cache.isDecoded(page.backgroundImage!)], everyElement(isFalse),
            reason: 'closing frees the pictures of the document');
      });
    });
  });
}
