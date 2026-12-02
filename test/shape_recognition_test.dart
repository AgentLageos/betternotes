import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/editing/shape_recognition.dart';

/// Shape recognition of the pen tool: hand-drawn strokes become clean shapes.

/// Points along [corners] (closed when [close]), [step] mm apart, with a slow wobble and jitter
/// like a hand-drawn stroke.
List<Offset> drawn(List<Offset> corners, {bool close = true, double step = 0.5, double wobble = 0.6, int seed = 1}) {
  final rnd = Random(seed);
  final path = close ? [...corners, corners.first] : corners;
  final out = <Offset>[];
  var t = 0.0;
  for (var i = 1; i < path.length; i++) {
    final a = path[i - 1], b = path[i];
    final n = max(1, ((b - a).distance / step).round());
    for (var k = 0; k < n; k++) {
      final p = a + (b - a) * (k / n);
      t += 0.15;
      out.add(p + Offset(sin(t) * wobble + (rnd.nextDouble() - 0.5) * 0.2, cos(t * 0.7) * wobble + (rnd.nextDouble() - 0.5) * 0.2));
    }
  }
  out.add(path.last);
  return out;
}

List<Offset> ellipsePoints(Offset c, double rx, double ry, {double from = 0, double sweep = 2 * pi, int seed = 2}) {
  final rnd = Random(seed);
  return [
    for (var i = 0; i <= 120; i++)
      c +
          Offset(rx * cos(from + sweep * i / 120), ry * sin(from + sweep * i / 120)) +
          Offset((rnd.nextDouble() - 0.5) * 0.8, (rnd.nextDouble() - 0.5) * 0.8),
  ];
}

void main() {
  group('lines', () {
    test('a wobbly line becomes straight between its ends', () {
      final s = recognizeShape(drawn([const Offset(10, 10), const Offset(80, 40)], close: false))!;
      expect(s.kind, RecognizedKind.line);
      expect(s.points, hasLength(2));
      expect((s.points.first - const Offset(10, 10)).distance, lessThan(1));
      expect((s.points.last - const Offset(80, 40)).distance, lessThan(1));
    });

    test('a nearly horizontal line becomes exactly horizontal', () {
      final s = recognizeShape(drawn([const Offset(10, 50), const Offset(90, 54)], close: false))!;
      expect(s.kind, RecognizedKind.line);
      expect(s.points.last.dy, closeTo(s.points.first.dy, 1e-9));
    });

    test('an arc is not a line', () {
      expect(recognizeShape(ellipsePoints(const Offset(50, 50), 30, 30, sweep: pi * 0.8)), isNull);
    });
  });

  group('closed shapes', () {
    test('rectangle', () {
      final s = recognizeShape(drawn([const Offset(10, 10), const Offset(70, 11), const Offset(71, 50), const Offset(9, 49)]))!;
      expect(s.kind, RecognizedKind.rectangle);
      expect(s.points, hasLength(5));
      expect(s.points.last, s.points.first);
      // aligned to the page
      for (var i = 0; i < 4; i++) {
        final d = s.points[i + 1] - s.points[i];
        expect(min(d.dx.abs(), d.dy.abs()), lessThan(1e-6));
      }
      final xs = s.points.map((p) => p.dx), ys = s.points.map((p) => p.dy);
      expect(xs.reduce(min), closeTo(10, 1.5));
      expect(xs.reduce(max), closeTo(70, 1.5));
      expect(ys.reduce(min), closeTo(10, 1.5));
      expect(ys.reduce(max), closeTo(50, 1.5));
    });

    test('a rotated rectangle stays rotated, with right angles', () {
      final c = const Offset(60, 60);
      Offset rot(double x, double y) => c + Offset(x * cos(0.5) - y * sin(0.5), x * sin(0.5) + y * cos(0.5));
      final s = recognizeShape(drawn([rot(-30, -15), rot(30, -15), rot(30, 15), rot(-30, 15)]))!;
      expect(s.kind, RecognizedKind.rectangle);
      for (var i = 0; i < 4; i++) {
        final a = s.points[i + 1] - s.points[i];
        final b = s.points[(i + 2) % 4] - s.points[i + 1];
        expect((a.dx * b.dx + a.dy * b.dy).abs() / (a.distance * b.distance), lessThan(1e-6));
      }
    });

    test('triangle', () {
      final s = recognizeShape(drawn([const Offset(50, 10), const Offset(90, 70), const Offset(10, 71)]))!;
      expect(s.kind, RecognizedKind.triangle);
      expect(s.points, hasLength(4));
      // the nearly flat base becomes flat
      final ys = [for (final p in s.points.take(3)) p.dy]..sort();
      expect(ys[2], closeTo(ys[1], 1e-6));
    });

    test('diamond becomes a clean quadrilateral', () {
      final s = recognizeShape(drawn([const Offset(50, 10), const Offset(80, 50), const Offset(50, 90), const Offset(20, 50)]))!;
      expect(s.kind, RecognizedKind.quadrilateral);
    });

    test('circle', () {
      final s = recognizeShape(ellipsePoints(const Offset(50, 50), 25, 24))!;
      expect(s.kind, RecognizedKind.circle);
      expect(s.smooth, isTrue);
      for (final p in s.points) {
        expect((p - const Offset(50, 50)).distance, closeTo(24.5, 1.5));
      }
    });

    test('ellipse', () {
      final s = recognizeShape(ellipsePoints(const Offset(50, 50), 40, 20))!;
      expect(s.kind, RecognizedKind.ellipse);
    });

    test('a circle that overshoots its start is still a circle', () {
      final s = recognizeShape(ellipsePoints(const Offset(50, 50), 25, 25, sweep: 2.25 * pi))!;
      expect(s.kind, RecognizedKind.circle);
    });

    test('a rectangle with a small gap is still a rectangle', () {
      final pts = drawn([const Offset(10, 10), const Offset(70, 10), const Offset(70, 50), const Offset(10, 50)]);
      final s = recognizeShape(pts.sublist(0, pts.length - 8))!;
      expect(s.kind, RecognizedKind.rectangle);
    });
  });

  group('not recognized', () {
    test('tiny strokes', () {
      expect(recognizeShape(drawn([const Offset(0, 0), const Offset(2, 1)], close: false)), isNull);
    });

    test('an open L', () {
      expect(recognizeShape(drawn([const Offset(10, 10), const Offset(10, 60), const Offset(60, 60)], close: false)), isNull);
    });

    test('a scribble', () {
      final rnd = Random(7);
      final pts = [for (var i = 0; i < 200; i++) Offset(50 + rnd.nextDouble() * 40, 50 + rnd.nextDouble() * 40)];
      expect(recognizeShape(pts), isNull);
    });

    test('a star', () {
      final star = [for (var i = 0; i < 10; i++) const Offset(50, 50) + Offset.fromDirection(i * pi / 5 - pi / 2, i.isEven ? 40 : 16)];
      expect(recognizeShape(drawn(star)), isNull);
    });

    test('a single point', () {
      expect(recognizeShape([const Offset(1, 1)]), isNull);
      expect(recognizeShape([]), isNull);
    });
  });
}
