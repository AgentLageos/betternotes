import 'package:betternotes/features/editor/editing/partial_erase.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Partial eraser geometry (R10-02).
void main() {
  Stroke line(List<Offset> points, {double width = 1, StrokeKind kind = StrokeKind.freehand}) => Stroke(
      color: Colors.black, width: -1, kind: kind, points: [for (final p in points) PointModel(pos: p, width: width)]);
  // a dense freehand line along y = 0 from x = 0 to 100, a point every 0.5 mm
  final dense = line([for (var x = 0.0; x <= 100; x += 0.5) Offset(x, 0)]);

  test('an eraser away from the stroke leaves it untouched', () {
    expect(cutStroke(dense, const Offset(50, 10), 3), isNull);
  });

  test('cutting the middle gives two pieces whose caps end at the eraser edge', () {
    final pieces = cutStroke(dense, const Offset(50, 0), 3)!;
    expect(pieces.length, 2);
    // radius 3 + half width 0.5: ends at x = 46.5 and starts at x = 53.5
    expect(pieces[0].points.first.pos, const Offset(0, 0));
    expect(pieces[0].points.last.pos.dx, closeTo(46.5, 1e-6));
    expect(pieces[1].points.first.pos.dx, closeTo(53.5, 1e-6));
    expect(pieces[1].points.last.pos, const Offset(100, 0));
    // new strokes, same look
    expect(pieces.map((p) => p.strokeID), isNot(contains(dense.strokeID)));
    expect(pieces[0].strokeID, isNot(pieces[1].strokeID));
    expect(pieces.every((p) => p.color == dense.color && p.kind == dense.kind), isTrue);
  });

  test('a long straight segment (shape) is split where it passes through', () {
    final rect = line(const [Offset(0, 0), Offset(100, 0), Offset(100, 50)], kind: StrokeKind.shape);
    final pieces = cutStroke(rect, const Offset(30, 0), 4)!;
    expect(pieces.length, 2);
    expect(pieces[0].points.map((p) => p.pos), [const Offset(0, 0), Offset(25.5, 0)]);
    expect(pieces[1].points.first.pos.dx, closeTo(34.5, 1e-6));
    expect(pieces[1].points.skip(1).map((p) => p.pos), const [Offset(100, 0), Offset(100, 50)]);
    expect(pieces[1].kind, StrokeKind.shape);
  });

  test('erasing an end shortens the stroke; erasing all of it leaves nothing', () {
    final pieces = cutStroke(dense, const Offset(0, 0), 3)!;
    expect(pieces.single.points.first.pos.dx, closeTo(3.5, 1e-6));
    expect(cutStroke(line(const [Offset(0, 0), Offset(2, 0)]), const Offset(1, 0), 5), isEmpty);
  });

  test('leftovers shorter than the stroke width are dropped', () {
    // the eraser leaves 0.6 mm at the start of a 3 mm wide stroke
    final wide = line([for (var x = 0.0; x <= 20; x += 0.2) Offset(x, 0)], width: 3);
    final pieces = cutStroke(wide, const Offset(5.6, 0), 3.5)!;
    expect(pieces.single.points.first.pos.dx, greaterThan(10));
  });

  test('widths are interpolated at the cut', () {
    final tapered = Stroke(color: Colors.black, width: -1, points: [
      PointModel(pos: const Offset(0, 0), width: 1),
      PointModel(pos: const Offset(100, 0), width: 3),
    ]);
    final pieces = cutStroke(tapered, const Offset(50, 0), 2)!;
    final end = pieces[0].points.last;
    expect(end.width, closeTo(1 + 2 * end.pos.dx / 100, 1e-9));
  });

  test('eraser steps cover a fast move, so no stroke in between is skipped', () {
    final thin = line(const [Offset(50, -20), Offset(50, 20)], width: 0.3);
    // two pointer events 40 mm apart, eraser radius 2: the stroke lies between them
    expect(eraserTouches(thin, const Offset(30, 0), 2) || eraserTouches(thin, const Offset(70, 0), 2), isFalse);
    final steps = eraserSteps(const Offset(30, 0), const Offset(70, 0), 2);
    expect(steps.last, const Offset(70, 0));
    expect(steps.any((s) => eraserTouches(thin, s, 2)), isTrue);
    for (var i = 1; i < steps.length; i++) {
      expect((steps[i] - steps[i - 1]).distance, lessThanOrEqualTo(1.0 + 1e-9));
    }
  });
}
