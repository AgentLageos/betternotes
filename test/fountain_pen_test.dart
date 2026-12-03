import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/editing/fountain_pen.dart';
import 'package:frognotes/features/editor/models/page/point.dart';

/// Fountain pen widths from pressure.
void main() {
  /// Widths of a straight stroke along x with [pressures], a point every [step] mm.
  List<PointModel> write(List<double> pressures, {double width = 0.4, double step = 0.1}) {
    final points = <PointModel>[];
    for (var i = 0; i < pressures.length; i++) {
      final pos = Offset(i * step, 0);
      points.add(PointModel(pos: pos, width: FountainPen.nextWidth(width, pressures[i], points.isEmpty ? null : points.last, pos)));
    }
    return points;
  }

  test('pressure maps to a width between the minimum and maximum ratio', () {
    expect(FountainPen.targetWidth(1, 0), closeTo(FountainPen.minRatio, 1e-9));
    expect(FountainPen.targetWidth(1, 1), closeTo(FountainPen.maxRatio, 1e-9));
    expect(FountainPen.targetWidth(1, 0.5), inExclusiveRange(FountainPen.minRatio, FountainPen.maxRatio));
    // out-of-range pressure is clamped
    expect(FountainPen.targetWidth(1, 3), closeTo(FountainPen.maxRatio, 1e-9));
  });

  test('the width follows a pressure change over distance, not per point', () {
    // the same jump in pressure written with sparse and with dense points
    final sparse = write([0.2, ...List.filled(10, 0.9)], step: 0.2);
    final dense = write([0.2, ...List.filled(40, 0.9)], step: 0.05);
    // after 2 mm both are at about the same width
    expect(sparse.last.width, closeTo(dense.last.width, 0.01));
    // and the change is gradual: no single step jumps all the way
    expect(dense[1].width, lessThan(FountainPen.targetWidth(0.4, 0.9) * 0.8));
  });

  test('steady pressure gives a steady width', () {
    final points = write(List.filled(50, 0.6));
    final w = FountainPen.targetWidth(0.4, 0.6);
    expect(points.every((p) => (p.width - w).abs() < 1e-9), isTrue);
  });

  group('taperEnd', () {
    final stroke = [for (var i = 0; i <= 100; i++) PointModel(pos: Offset(i * 0.1, 0), width: 0.4)];

    test('narrows the last part of the stroke towards the end', () {
      final tapered = FountainPen.taperEnd(stroke, 0.4);
      expect(tapered.first.width, 0.4);
      expect(tapered.last.width, closeTo(0.4 * FountainPen.taperTo, 1e-9));
      // over 2.5 × the width (1 mm): points before that are untouched
      expect(tapered[stroke.length - 12].width, 0.4);
      for (var i = stroke.length - 10; i < stroke.length; i++) {
        expect(tapered[i].width, lessThanOrEqualTo(tapered[i - 1].width));
      }
      // the original list is left alone
      expect(stroke.last.width, 0.4);
    });

    test('dots and very short strokes stay as they are', () {
      final dot = [PointModel(pos: Offset.zero, width: 0.4)];
      expect(FountainPen.taperEnd(dot, 0.4), same(dot));
      final comma = [for (var i = 0; i < 5; i++) PointModel(pos: Offset(i * 0.1, 0), width: 0.4)];
      expect(FountainPen.taperEnd(comma, 0.4), same(comma));
    });
  });

  test('pressure is normalized from the device range', () {
    expect(normalizedPressure(0.5, 0, 1), 0.5);
    expect(normalizedPressure(2, 0, 4), 0.5);
    expect(normalizedPressure(1.3, 0, 1), 1.0);
    expect(normalizedPressure(0.7, 0, 0), 0.7);
  });
}
