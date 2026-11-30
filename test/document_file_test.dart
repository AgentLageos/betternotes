import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:frognotes/core/bnf/bnf_repository.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/image_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Encodes and decodes pages through a real `.bnf` file (models + repository together).

Future<ui.Image> solidImage(int width, int height, Color color) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = color);
  return recorder.endRecording().toImage(width, height);
}

/// PNG bytes of a [width] × [height] picture in [color].
Future<Uint8List> solidPng(int width, int height, Color color) async {
  final image = await solidImage(width, height, color);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// Pixel size of encoded image [bytes] (without decoding the picture).
Future<(int, int)> pngSize(Uint8List bytes) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final descriptor = await ui.ImageDescriptor.encoded(buffer);
  final size = (descriptor.width, descriptor.height);
  descriptor.dispose();
  buffer.dispose();
  return size;
}

Stroke stroke(double x, {StrokeType type = StrokeType.normal, StrokeKind kind = StrokeKind.freehand, StrokeInk ink = StrokeInk.pen, StrokeDash? dash}) => Stroke(
      color: const Color(0xFF112233),
      width: 1.5,
      strokeType: type,
      kind: kind,
      ink: ink,
      dash: dash,
      points: [
        PointModel(pos: Offset(x, 1), width: 1),
        PointModel(pos: Offset(x + 2, 3), width: 1.2),
      ],
    );

void expectSameStrokes(List<Stroke> actual, List<Stroke> expected) {
  expect(actual.length, expected.length);
  for (var i = 0; i < expected.length; i++) {
    expect(actual[i].strokeID, expected[i].strokeID);
    expect(actual[i].color.toARGB32(), expected[i].color.toARGB32());
    expect(actual[i].width, expected[i].width);
    expect(actual[i].strokeType, expected[i].strokeType);
    expect(actual[i].kind, expected[i].kind);
    expect(actual[i].ink, expected[i].ink);
    expect(actual[i].dash, expected[i].dash);
    expect([for (final pt in actual[i].points) (pt.pos, pt.width)],
        [for (final pt in expected[i].points) (pt.pos, pt.width)]);
  }
}

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('document_file_test'));
  tearDown(() async => dir.delete(recursive: true));

  testWidgets('page with strokes and images survives save -> load', (tester) async {
    await tester.runAsync(() async {
      final image = ImageModel(height: 20, width: 40, position: const Offset(5, 6), rotation: 0.5, encodedBytes: await solidPng(8, 4, Colors.red));
      final copy = image.copy(); // same picture -> must be stored once
      final background = ImageModel(height: 297, width: 210, position: Offset.zero, rotation: 0, encodedBytes: await solidPng(2, 3, Colors.blue));

      final page = PageModel(
        pageWidth: 210,
        pageHeight: 297,
        pageColor: const Color(0xFFFAFAFA),
        strokes: [stroke(1), stroke(10, type: StrokeType.dotted), stroke(20, kind: StrokeKind.shape), stroke(30, ink: StrokeInk.marker), stroke(35, ink: StrokeInk.pencil), stroke(40, dash: const StrokeDash(on: 2, off: 1.5, solidFrom: 2))],
        backgroundStrokes: [stroke(50)],
        images: [image, copy],
        backgroundImage: background,
        verticalSpaces: [5, 10],
        horizontalSpaces: [7],
      );
      final empty = PageModel(pageWidth: 100, pageHeight: 100);

      final doc = DocumentModel(
        pages: [page, empty],
        created: DateTime(2026, 1, 2),
        author: 'a',
        title: 't',
        pageList: [page.pageID, empty.pageID],
        pageHeights: [297, 100],
      );
      final path = p.join(dir.path, 'doc.bnf');
      await (await createDocumentFile(path, doc)).close();

      final repo = await BnfRepository.open(path);
      expect(repo.imageIDs.length, 2); // image + copy share one block, plus background
      expect(repo.metadata['pageList'], [page.pageID, empty.pageID]);

      final records = await repo.readPages([page.pageID, empty.pageID]);
      final loaded = await decodePages(repo, [records[page.pageID]!, records[empty.pageID]!]);

      final p0 = loaded[0];
      expect(p0.pageID, page.pageID);
      expect((p0.pageWidth, p0.pageHeight), (210.0, 297.0));
      expect(p0.pageColor.toARGB32(), 0xFFFAFAFA);
      expect(p0.verticalSpaces, [5.0, 10.0]);
      expect(p0.horizontalSpaces, [7.0]);
      expectSameStrokes(p0.strokes, page.strokes);
      expectSameStrokes(p0.backgroundStrokes, page.backgroundStrokes);
      expect([for (final i in p0.images) (i.imageID, i.position, i.width, i.height, i.rotation)],
          [for (final i in page.images) (i.imageID, i.position, i.width, i.height, i.rotation)]);
      expect(await pngSize(p0.images[0].bytes), (8, 4));
      expect((await pngSize(p0.backgroundImage!.bytes)).$2, 3);
      expect(p0.images[0].pictureID, image.pictureID);
      expect(loaded[1].backgroundImage, isNull);
      expect(loaded[1].images, isEmpty);

      // Saving the loaded page again writes nothing: same bytes, images already stored.
      final encoded = await encodePages([p0]);
      expect(await repo.write(pages: encoded.pages, images: encoded.images, metadata: doc.toMetadata()), isFalse);
    });
  });

  testWidgets('original encoded bytes are stored as they are', (tester) async {
    await tester.runAsync(() async {
      final png = await solidPng(3, 3, Colors.green);
      final model = ImageModel(height: 1, width: 1, position: Offset.zero, rotation: 0, encodedBytes: png);
      final encoded = await model.encode();
      expect(identical(encoded.image, png), isTrue);
      expect(encoded.blockID, ImageModel.contentID(png));
      expect(ImageModel.contentID(png), lessThan(1 << 53));
      expect(ImageModel.contentID(Uint8List.fromList([...png, 0])), isNot(encoded.blockID));
    });
  });

  test('models are immutable', () {
    final stroke = stroke1();
    final page = PageModel(strokes: [stroke]);
    expect(() => page.strokes.add(stroke), throwsUnsupportedError);
    expect(() => page.strokes.single.points.add(stroke.points.first), throwsUnsupportedError);
    expect(identical(stroke.points, page.strokes.single.points), isFalse); // frozen copy, caller's list untouched

    final doc = DocumentModel(pages: [page], created: DateTime(2026), author: '', title: '', pageList: [page.pageID]);
    expect(() => doc.pageList.add(1), throwsUnsupportedError);
    expect(() => doc.pages.clear(), throwsUnsupportedError);
    expect(doc.copyWith(currentPageIndex: 3).docID, doc.docID);
  });

  test('single-point strokes are stored with one segment', () {
    final dot = Stroke(color: Colors.black, width: 1, points: [const PointModel(pos: Offset(1, 2), width: 1)]);
    expect(dot.frozen().points.length, 2);
    expect(PageModel(strokes: [dot]).strokes.single.points.length, 2);
  });

  // The mesh renderer sends Stroke.meshPoints to Rust; decoded pages build it in the background
  // isolate (R9-07). It must equal the points, also after a save -> load, and must follow the
  // point list of a stroke still being drawn.
  List<double> flat(Stroke s) => [for (final pt in s.points) ...[pt.pos.dx, pt.pos.dy, pt.width]];

  testWidgets('mesh points match the stroke points after decoding', (tester) async {
    await tester.runAsync(() async {
      final path = p.join(dir.path, 'doc.bnf');
      final strokes = [
        for (var i = 0; i < 20; i++)
          Stroke(color: Colors.black, width: 1, points: [
            for (var j = 0; j < 5 + i; j++) PointModel(pos: Offset(i + j * 0.37, j * 1.25 - i), width: 0.5 + j * 0.01),
          ]),
      ];
      final page = PageModel(strokes: strokes, backgroundStrokes: [stroke1()]);
      final doc = DocumentModel(pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [297]);
      final repo = await createDocumentFile(path, doc);
      final records = await repo.readPages([page.pageID]);
      final loaded = (await decodePages(repo, [records[page.pageID]!])).single;
      await repo.close();

      for (final s in [...loaded.strokes, ...loaded.backgroundStrokes]) {
        expect(s.meshPoints, Float32List.fromList(flat(s)));
      }
      expect([for (final s in loaded.strokes) flat(s)], [for (final s in page.strokes) flat(s)]);
    });
  });

  test('mesh points of a stroke being drawn follow its points', () {
    final points = [const PointModel(pos: Offset(1, 1), width: 1)];
    final live = Stroke(color: Colors.black, width: 1, points: points);
    expect(live.meshPoints.length, 3);
    points.add(const PointModel(pos: Offset(2, 3), width: 0.5));
    expect(live.meshPoints, Float32List.fromList([1, 1, 1, 2, 3, 0.5]));
  });

  // ET-02/ET-03: the ink byte and the dash pattern come after the points; strokes saved before
  // they existed read as solid pen strokes.
  test('strokes without the ink byte or dash pattern still read', () {
    final dashed = stroke(1, ink: StrokeInk.marker, dash: const StrokeDash(on: 0, off: 2, solidFrom: 5));
    expectSameStrokes([Stroke.fromBytes(dashed.toBytes())], [dashed]);

    final plain = stroke(1, ink: StrokeInk.marker);
    final bytes = plain.toBytes(); // ..., ink, dash flag 0
    final beforeDashes = Stroke.fromBytes(Uint8List.sublistView(bytes, 0, bytes.length - 1));
    expectSameStrokes([beforeDashes], [plain]);
    final beforeMarkers = Stroke.fromBytes(Uint8List.sublistView(bytes, 0, bytes.length - 2));
    expectSameStrokes([beforeMarkers], [plain.copyWith(ink: StrokeInk.pen)]);
  });
}

Stroke stroke1() => Stroke(color: Colors.black, width: 1, points: [const PointModel(pos: Offset(1, 1), width: 1), const PointModel(pos: Offset(2, 2), width: 1)]);
