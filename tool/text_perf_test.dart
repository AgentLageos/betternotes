// Text box performance: writes a document of typed pages for measuring on a device and times the
// text work on this machine.
//
// Not part of the normal test run (lives in tool/). Run with:
//   flutter test tool/text_perf_test.dart
// Environment variables (all optional):
//   BN_OUT    output path                   (default: build/perf_text.bnf)
//   BN_PAGES  number of pages               (default: 10)
//   BN_BOXES  text boxes per page           (default: 24)
//   BN_WORDS  words per page                (default: 700, a full typed A4 page)
//   BN_PT     font size in points           (default: 11)
//
// Every page is filled with paragraphs (one text box each) of deterministic pseudo-text over a
// lined background. The timings here use the test font (flutter_test), so they show the order of
// magnitude and how the cost grows; the numbers that count come from the device (a BN_MEASURE
// build logs "texts: ... boxes painted in ... ms" for the first paint of each page, which
// includes the layout).
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/text_box_model.dart';

const pageW = 210.0, pageH = 297.0, margin = 20.0;

const _words = [
  'the', 'of', 'and', 'a', 'to', 'in', 'is', 'that', 'for', 'it', 'as', 'with', 'on', 'be', 'by',
  'this', 'are', 'from', 'at', 'or', 'an', 'which', 'function', 'derivative', 'integral', 'matrix',
  'vector', 'equation', 'theorem', 'therefore', 'probability', 'distribution', 'energy', 'system',
  'process', 'example', 'definition', 'lecture', 'chapter', 'result', 'proof', 'value', 'given',
  'Übung', 'Lösung', 'größer', 'Straße', 'x²', 'λ', '→', '∫', '≤', 'é',
];

/// Paragraphs of about [words] words in total, split into [boxes] boxes, placed down the page.
List<TextBoxModel> typedPage(Random rnd, {required int boxes, required int words, required double fontSize}) {
  final width = pageW - 2 * margin;
  final lineHeight = fontSize * TextBoxModel.lineHeight;
  // rough wrap estimate (half a font size per character) to place the boxes one below the other
  final charsPerLine = width / (fontSize * 0.5);
  final texts = <TextBoxModel>[];
  var y = margin;
  for (var b = 0; b < boxes; b++) {
    final count = (words / boxes * (0.6 + rnd.nextDouble() * 0.8)).round();
    final buffer = StringBuffer();
    for (var i = 0; i < count; i++) {
      final word = _words[rnd.nextInt(_words.length)];
      buffer.write(i == 0 ? word[0].toUpperCase() + word.substring(1) : word);
      buffer.write(i == count - 1 ? '.' : (rnd.nextDouble() < 0.08 ? ', ' : ' '));
    }
    final text = buffer.toString();
    final lines = (text.length / charsPerLine).ceil();
    if (y + lines * lineHeight > pageH - margin) break;
    final color = b % 7 == 3 ? const Color(0xFF1565C0) : Colors.black;
    texts.add(TextBoxModel(position: Offset(margin, y), width: width, text: text, fontSize: fontSize, color: color));
    y += lines * lineHeight + lineHeight * 0.6;
  }
  return texts;
}

double _ms(Stopwatch w) => w.elapsedMicroseconds / 1000;

void main() {
  test('text box performance document and timings', () async {
    final env = Platform.environment;
    final out = env['BN_OUT'] ?? 'build/perf_text.bnf';
    final pageCount = int.parse(env['BN_PAGES'] ?? '10');
    final boxes = int.parse(env['BN_BOXES'] ?? '24');
    final words = int.parse(env['BN_WORDS'] ?? '700');
    final fontSize = TextBoxModel.pointsToMm(double.parse(env['BN_PT'] ?? '11'));

    final pages = [
      for (var i = 0; i < pageCount; i++)
        PageModel(pageWidth: pageW, pageHeight: pageH, texts: typedPage(Random(2000 + i), boxes: boxes, words: words, fontSize: fontSize))
            .withBackgroundSpacing([fontSize * TextBoxModel.lineHeight], [], const Color(0xFFB0BEC5), 0.15),
    ];

    // Timings per page, on this machine.
    final layout = <double>[], paint = <double>[], raster = <double>[], encode = <double>[], decode = <double>[];
    for (final page in pages) {
      final fresh = [for (final t in page.texts) t.copyWith()];  //not laid out yet
      final w = Stopwatch()..start();
      for (final t in fresh) {
        t.painter;
      }
      layout.add(_ms(w));

      w.reset();
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      for (final t in fresh) {
        t.paint(canvas);
      }
      final picture = recorder.endRecording();
      paint.add(_ms(w));

      // rasterized at 5 px per mm (a tablet at fit width: 1050 × 1485 px)
      w.reset();
      final image = await (() {
        final r = ui.PictureRecorder();
        Canvas(r)
          ..scale(5)
          ..drawPicture(picture);
        return r.endRecording().toImage((pageW * 5).round(), (pageH * 5).round());
      })();
      raster.add(_ms(w));
      image.dispose();
      picture.dispose();

      w.reset();
      final bytes = (await page.encode()).bytes;
      encode.add(_ms(w));
      w.reset();
      PageModel.decodeWithoutImages(bytes);
      decode.add(_ms(w));
    }

    String stats(List<double> v) {
      final sorted = [...v]..sort();
      return 'median ${sorted[sorted.length ~/ 2].toStringAsFixed(2)}, max ${sorted.last.toStringAsFixed(2)} ms';
    }

    final boxCount = pages.fold<int>(0, (a, p) => a + p.texts.length);
    final chars = pages.fold<int>(0, (a, p) => a + p.texts.fold<int>(0, (b, t) => b + t.text.length));
    print('per page (${(boxCount / pageCount).toStringAsFixed(1)} boxes, ${(chars / pageCount).round()} characters):');
    print('  layout  ${stats(layout)}');
    print('  paint   ${stats(paint)} (recording, laid out)');
    print('  raster  ${stats(raster)} (5 px/mm, software)');
    print('  encode  ${stats(encode)}');
    print('  decode  ${stats(decode)}');

    // Typing: one more character in a long box means one relayout of that box.
    final long = pages.first.texts.reduce((a, b) => a.text.length > b.text.length ? a : b);
    final w = Stopwatch()..start();
    const keys = 200;
    for (var i = 0; i < keys; i++) {
      long.copyWith(text: '${long.text}${'x' * i}').painter;
    }
    print('  keystroke relayout of a ${long.text.length}-character box: ${(_ms(w) / keys).toStringAsFixed(3)} ms');

    final doc = DocumentModel(
      pages: pages,
      created: DateTime(2026, 12, 2),
      author: 'generator',
      title: 'Text performance test',
      pageList: [for (final p in pages) p.pageID],
      pageHeights: [for (final p in pages) p.pageHeight],
    );
    final file = File(out);
    if (file.existsSync()) file.deleteSync();
    file.parent.createSync(recursive: true);
    await (await createDocumentFile(out, doc)).close();
    print('wrote $out: $pageCount pages, $boxCount text boxes, $chars characters, ${file.lengthSync()} bytes');
  });
}
