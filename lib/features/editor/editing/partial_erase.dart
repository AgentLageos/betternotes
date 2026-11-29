import 'dart:math' as math;
import 'dart:ui';

import 'package:betternotes/core/utils/id_generator.dart';

import '../models/page/point.dart';
import '../models/page/stroke.dart';

/// Partial eraser (R10-02, decided with the project owner 2026-11-29): cuts strokes where a
/// circular eraser passes, on the stored input points. Points inside the eraser are dropped; where
/// a segment crosses the eraser's edge a new end point is inserted (width interpolated), at the
/// eraser radius plus half the stroke width, so the piece's round cap ends at the eraser's edge.
/// Pieces are smoothed again from their own points by the renderer, so the curve right at a cut
/// can move slightly. Pieces shorter than their stroke width are dropped (no stray dots).

/// Eraser positions from [from] to [to] at most half the eraser [radius] apart (including [to],
/// excluding [from]), so a fast move can't skip strokes between two pointer events.
List<Offset> eraserSteps(Offset? from, Offset to, double radius) {
  if (from == null) return [to];
  final distance = (to - from).distance;
  final step = math.max(radius / 2, 0.01);
  final count = math.max(1, (distance / step).ceil());
  return [for (var i = 1; i <= count; i++) Offset.lerp(from, to, i / count)!];
}

/// Whether a circular eraser at [center] with [radius] touches [stroke] (drawn width included).
bool eraserTouches(Stroke stroke, Offset center, double radius) {
  final points = stroke.points;
  if (points.isEmpty) return false;
  for (var i = 0; i < points.length; i++) {
    if (_inside(points[i], center, radius)) return true;
    if (i > 0 && _crossings(points[i - 1], points[i], center, radius) != null) return true;
  }
  return false;
}

/// [stroke] cut by a circular eraser at [center] with [radius]: null if the eraser doesn't touch
/// it, otherwise the remaining pieces (maybe none) as new strokes with new IDs.
List<Stroke>? cutStroke(Stroke stroke, Offset center, double radius) {
  final points = stroke.points;
  if (points.isEmpty || !eraserTouches(stroke, center, radius)) return null;

  final pieces = <List<PointModel>>[];
  var current = <PointModel>[];
  void close() {
    if (current.isNotEmpty) pieces.add(current);
    current = <PointModel>[];
  }

  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final inside = _inside(p, center, radius);
    if (i > 0) {
      final prev = points[i - 1];
      final prevInside = _inside(prev, center, radius);
      final crossings = _crossings(prev, p, center, radius);
      if (!prevInside && inside) {
        // entering: end the piece at the entry point
        if (crossings != null) current.add(_lerp(prev, p, crossings.$1));
        close();
      } else if (prevInside && !inside) {
        // leaving: start a new piece at the exit point
        if (crossings != null) current.add(_lerp(prev, p, crossings.$2));
      } else if (!prevInside && !inside && crossings != null) {
        // a long segment passing through the eraser (shapes, lines): split it
        current.add(_lerp(prev, p, crossings.$1));
        close();
        current.add(_lerp(prev, p, crossings.$2));
      }
    }
    if (!inside) current.add(p);
  }
  close();

  return [
    for (final piece in pieces)
      if (_length(piece) >= _maxWidth(piece)) stroke.copyWith(points: piece, strokeID: IdGenerator.next()),
  ];
}

bool _inside(PointModel p, Offset center, double radius) =>
    (p.pos - center).distance < radius + p.width / 2;

/// Where segment [a]→[b] enters and leaves the eraser circle, as fractions along it (entry ≤
/// exit, either may lie outside 0..1 when that end is inside); null if the segment's line misses
/// the circle or the circle lies beyond the segment's ends. The circle's radius includes half the
/// segment's mean width.
(double, double)? _crossings(PointModel a, PointModel b, Offset center, double radius) {
  final r = radius + (a.width + b.width) / 4;
  final d = b.pos - a.pos;
  final f = a.pos - center;
  final aa = d.dx * d.dx + d.dy * d.dy;
  if (aa < 1e-12) return null;
  final bb = 2 * (f.dx * d.dx + f.dy * d.dy);
  final cc = f.dx * f.dx + f.dy * f.dy - r * r;
  final disc = bb * bb - 4 * aa * cc;
  if (disc <= 0) return null;
  final root = math.sqrt(disc);
  final t1 = (-bb - root) / (2 * aa);
  final t2 = (-bb + root) / (2 * aa);
  if (t2 < 0 || t1 > 1) return null;
  return (t1.clamp(0.0, 1.0), t2.clamp(0.0, 1.0));
}

PointModel _lerp(PointModel a, PointModel b, double t) =>
    PointModel(pos: Offset.lerp(a.pos, b.pos, t)!, width: a.width + (b.width - a.width) * t);

double _length(List<PointModel> points) {
  var length = 0.0;
  for (var i = 1; i < points.length; i++) {
    length += (points[i].pos - points[i - 1].pos).distance;
  }
  return length;
}

double _maxWidth(List<PointModel> points) => points.map((p) => p.width).reduce(math.max);
