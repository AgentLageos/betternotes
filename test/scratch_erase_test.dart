import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/editing/scratch_erase.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';

/// Scratch to erase of the pen tool.
void main() {
  Stroke stroke(List<Offset> points, {double width = 0.4}) =>
      Stroke(color: Colors.black, width: -1, points: [for (final p in points) PointModel(pos: p, width: width)]);

  /// A path through [corners], a point every [step] mm, with a little jitter.
  List<Offset> path(List<Offset> corners, {double step = 0.3, int seed = 1}) {
    final rnd = Random(seed);
    final out = <Offset>[];
    for (var i = 1; i < corners.length; i++) {
      final a = corners[i - 1], b = corners[i];
      final n = max(1, ((b - a).distance / step).round());
      for (var k = 0; k < n; k++) {
        out.add(a + (b - a) * (k / n) + Offset((rnd.nextDouble() - 0.5) * 0.15, (rnd.nextDouble() - 0.5) * 0.15));
      }
    }
    out.add(corners.last);
    return out;
  }

  /// A zigzag scribble from x0 to x1 between y0 and y1 with [swings] strokes up and down.
  List<Offset> zigzag(double x0, double x1, double y0, double y1, int swings) =>
      path([for (var i = 0; i <= swings; i++) Offset(x0 + (x1 - x0) * i / swings, i.isEven ? y0 : y1)]);

  /// Back and forth along the same horizontal line.
  List<Offset> backAndForth(double x0, double x1, double y, int swings) =>
      path([for (var i = 0; i <= swings; i++) Offset(i.isEven ? x0 : x1, y + i * 0.4)]);

  // a "word": a few short strokes between x 10..30, y 10..15
  final word = [
    stroke(path([const Offset(10, 15), const Offset(12, 10), const Offset(14, 15)])),
    stroke(path([const Offset(16, 10), const Offset(16, 15), const Offset(19, 15)])),
    stroke(path([const Offset(21, 12), const Offset(24, 12), const Offset(24, 15), const Offset(21, 15), const Offset(21, 12)])),
    stroke(path([const Offset(26, 10), const Offset(29, 15)])),
  ];
  final idsOfWord = word.map((s) => s.strokeID).toSet();

  group('isScratch', () {
    test('a zigzag across a word and a back-and-forth scribble are scratches', () {
      expect(isScratch(zigzag(9, 31, 9, 16, 10)), isTrue);
      expect(isScratch(backAndForth(9, 31, 11, 6)), isTrue);
    });

    test('lines, curves, shapes and small dots are not', () {
      expect(isScratch(path([const Offset(0, 0), const Offset(40, 3)])), isFalse);
      expect(isScratch(path([const Offset(0, 0), const Offset(20, 0), const Offset(20, 20), const Offset(0, 20), const Offset(0, 0)])), isFalse);
      expect(isScratch(path([for (var a = 0.0; a <= 2 * pi; a += 0.2) Offset(10 + 8 * cos(a), 10 + 8 * sin(a))])), isFalse);
      expect(isScratch(path([const Offset(0, 0), const Offset(0.5, 0.5)])), isFalse);
      // a check mark and a single "v"
      expect(isScratch(path([const Offset(0, 5), const Offset(3, 9), const Offset(10, 0)])), isFalse);
    });
  });

  group('scratchedStrokes', () {
    test('a scribble over a word erases all of its strokes', () {
      final erased = scratchedStrokes(zigzag(9, 31, 9, 16, 12), 0.4, word)!;
      expect(erased.map((s) => s.strokeID).toSet(), idsOfWord);
    });

    test('only what lies under the scribble goes', () {
      // over the first two strokes only
      final erased = scratchedStrokes(zigzag(9, 19.5, 9, 16, 8), 0.4, word)!;
      expect(erased.map((s) => s.strokeID).toSet(), {word[0].strokeID, word[1].strokeID});
    });

    test('a long line crossing the scribble stays', () {
      final underline = stroke(path([const Offset(0, 13), const Offset(100, 13)]));
      final erased = scratchedStrokes(zigzag(9, 31, 9, 16, 12), 0.4, [...word, underline])!;
      expect(erased, isNot(contains(underline)));
      expect(erased.length, word.length);
    });

    test('a small dot between the swings goes with the word', () {
      final dot = stroke([const Offset(20, 9.5)]);
      final erased = scratchedStrokes(zigzag(9, 31, 9, 16, 12), 0.4, [...word, dot])!;
      expect(erased, contains(dot));
    });

    test('a scribble over nothing, or no scribble at all, erases nothing', () {
      expect(scratchedStrokes(zigzag(60, 80, 60, 66, 12), 0.4, word), isNull);
      expect(scratchedStrokes(path([const Offset(9, 12), const Offset(31, 12)]), 0.4, word), isNull);
    });
  });

  test('scratchToErase is stored with the pen and off by default', () {
    expect(PenTool().scratchToErase, isFalse);
    expect(PenTool.fromJson(PenTool(scratchToErase: true).toJson()).scratchToErase, isTrue);
    // setups saved before the option existed
    final old = PenTool().toJson()..remove('scratchToErase');
    expect(PenTool.fromJson(old).scratchToErase, isFalse);
  });
}
