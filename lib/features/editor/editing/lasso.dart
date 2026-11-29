import 'dart:math' as math;
import 'dart:ui';

import '../models/page/stroke.dart';

/// Lasso hit test (R10-03, decided with the project owner 2026-11-29: stays in Dart, runs once per
/// lasso). The lasso is a closed polygon. A stroke **touches** it if one of its points lies inside
/// or one of its segments comes closer to a lasso edge than half the line width (so a lasso across
/// a long straight edge of a shape finds it); it lies **inside** if all its points are inside and
/// no segment crosses a lasso edge.
class Lasso {
  Lasso(List<Offset> polygon) : _points = polygon {
    if (_points.length < 3) return;
    var left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
    for (final p in _points) {
      left = math.min(left, p.dx);
      top = math.min(top, p.dy);
      right = math.max(right, p.dx);
      bottom = math.max(bottom, p.dy);
    }
    bounds = Rect.fromLTRB(left, top, right, bottom);
    for (var i = 0; i < _points.length; i++) {
      final a = _points[i], b = _points[(i + 1) % _points.length];
      for (final cell in _cells(Rect.fromPoints(a, b))) {
        (_grid[cell] ??= []).add(i);
      }
    }
  }

  final List<Offset> _points;
  Rect bounds = Rect.zero;

  /// Lasso edges by grid cell, so a stroke segment is only compared with nearby edges.
  static const _cell = 5.0;
  final Map<(int, int), List<int>> _grid = {};

  Iterable<(int, int)> _cells(Rect r) sync* {
    for (var x = (r.left / _cell).floor(); x <= (r.right / _cell).floor(); x++) {
      for (var y = (r.top / _cell).floor(); y <= (r.bottom / _cell).floor(); y++) {
        yield (x, y);
      }
    }
  }

  bool contains(Offset p) {
    var inside = false;
    for (var i = 0, j = _points.length - 1; i < _points.length; j = i++) {
      final a = _points[i], b = _points[j];
      if ((a.dy > p.dy) != (b.dy > p.dy) && p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
        inside = !inside;
      }
    }
    return inside;
  }

  /// Smallest distance between segment [a]–[b] and the nearby lasso edges (infinity if none is
  /// within [reach]).
  double _distanceToEdges(Offset a, Offset b, double reach) {
    var best = double.infinity;
    final seen = <int>{};
    for (final cell in _cells(Rect.fromPoints(a, b).inflate(reach))) {
      for (final i in _grid[cell] ?? const <int>[]) {
        if (!seen.add(i)) continue;
        final d = _segmentDistance(a, b, _points[i], _points[(i + 1) % _points.length]);
        if (d < best) best = d;
      }
    }
    return best;
  }

  bool touches(Stroke stroke) {
    final points = stroke.points;
    if (_points.length < 3 || points.isEmpty) return false;
    for (final p in points) {
      if (contains(p.pos)) return true;
    }
    for (var i = 0; i < points.length; i++) {
      final a = points[i], b = points[math.min(i + 1, points.length - 1)];
      final half = math.max(a.width, b.width) / 2;
      if (_distanceToEdges(a.pos, b.pos, half) <= half) return true;
    }
    return false;
  }

  bool inside(Stroke stroke) {
    final points = stroke.points;
    if (_points.length < 3 || points.isEmpty) return false;
    for (final p in points) {
      if (!contains(p.pos)) return false;
    }
    for (var i = 1; i < points.length; i++) {
      if (_distanceToEdges(points[i - 1].pos, points[i].pos, 0) == 0) return false;
    }
    return true;
  }
}

/// Distance between segments [a]–[b] and [c]–[d] (0 if they cross).
double _segmentDistance(Offset a, Offset b, Offset c, Offset d) {
  if (_cross(a, b, c, d)) return 0;
  return [
    _pointSegment(a, c, d),
    _pointSegment(b, c, d),
    _pointSegment(c, a, b),
    _pointSegment(d, a, b),
  ].reduce(math.min);
}

double _orient(Offset a, Offset b, Offset c) => (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);

bool _cross(Offset a, Offset b, Offset c, Offset d) {
  final d1 = _orient(c, d, a), d2 = _orient(c, d, b), d3 = _orient(a, b, c), d4 = _orient(a, b, d);
  return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0));
}

double _pointSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}
