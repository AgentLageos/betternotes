import 'dart:math';
import 'dart:ui';

/// What [recognizeShape] turned a pen stroke into.
enum RecognizedKind {
  line,
  triangle,
  rectangle,
  /// Four corners that are not close to right angles (diamond, parallelogram, ...).
  quadrilateral,
  circle,
  ellipse,
}

/// A clean shape replacing a hand-drawn pen stroke (shape recognition of the pen tool).
/// [points] are page coordinates (mm); closed shapes repeat their first point at the end.
class RecognizedShape {
  final RecognizedKind kind;
  final List<Offset> points;

  const RecognizedShape(this.kind, this.points);

  /// Circles and ellipses are drawn smooth; lines and polygons with sharp corners.
  bool get smooth => kind == RecognizedKind.circle || kind == RecognizedKind.ellipse;
}

/// Tunables, all relative to the size of the drawing (diagonal of its bounds) unless noted.
class _Tune {
  /// Strokes smaller than this (mm) are never converted (dots, letters).
  static const minSize = 4.0;

  /// Line: the farthest point may be this far from the straight line (relative to its length).
  static const lineDeviation = 0.07;

  /// Line: drawn path at most this much longer than the straight line.
  static const lineDetour = 1.15;

  /// Closed shapes: start and end at most this far apart.
  static const closedGap = 0.25;

  /// Corner search: Douglas-Peucker tolerance.
  static const cornerTolerance = 0.06;

  /// Corners turning less than this are dropped (radians).
  static const minTurn = 30 * pi / 180;

  /// Edges shorter than this are merged away.
  static const minEdge = 0.12;

  /// Accepted mean distance of the drawing from the clean shape.
  static const maxPolygonError = 0.035;
  static const maxEllipseError = 0.04;

  /// Rectangles: corners at most this far from 90°.
  static const rightAngleTolerance = 12 * pi / 180;

  /// Ellipses with axes closer than this ratio become circles.
  static const circleRatio = 0.8;

  /// Lines and edges this close to horizontal/vertical are aligned to it.
  static const axisSnap = 7 * pi / 180;
}

/// Recognizes a line, triangle, rectangle (or other quadrilateral), circle or ellipse in a
/// hand-drawn stroke and returns its clean version, or null when the stroke is none of them.
RecognizedShape? recognizeShape(List<Offset> input) {
  final pts = _dedupe(input);
  if (pts.length < 2) return null;

  final bounds = _bounds(pts);
  final size = Offset(bounds.width, bounds.height).distance;
  if (size < _Tune.minSize) return null;

  final line = _recognizeLine(pts);
  if (line != null) return line;

  // Everything else is closed: start and end must (nearly) meet, once an overshoot is cut off.
  final loop = _trimOvershoot(pts);
  if (loop.length < 4 || (loop.last - loop.first).distance > _Tune.closedGap * size) return null;

  final samples = _resampleClosed(loop, 96);
  final loopSize = Offset(_bounds(samples).width, _bounds(samples).height).distance;
  if (loopSize < _Tune.minSize) return null;

  final ellipse = _fitEllipse(samples, loopSize);
  final polygon = _fitPolygon(samples, loopSize);

  if (polygon != null &&
      polygon.error < _Tune.maxPolygonError &&
      (ellipse == null || polygon.error < ellipse.error)) {
    return polygon.shape;
  }
  if (ellipse != null && ellipse.error < _Tune.maxEllipseError) return ellipse.shape;
  return null;
}

// ---------------------------------------------------------------------------------------------
// Lines

RecognizedShape? _recognizeLine(List<Offset> pts) {
  final a = pts.first;
  var b = pts.last;
  final chord = (b - a).distance;
  if (chord < _Tune.minSize) return null;
  if (_length(pts) > _Tune.lineDetour * chord) return null;
  final maxDev = pts.map((p) => _distToSegment(p, a, b)).reduce(max);
  if (maxDev > _Tune.lineDeviation * chord) return null;

  final d = b - a;
  final angle = atan2(d.dy, d.dx);
  final snapped = _snapAngle(angle);
  if (snapped != angle) b = a + Offset(cos(snapped), sin(snapped)) * chord;
  return RecognizedShape(RecognizedKind.line, [a, b]);
}

// ---------------------------------------------------------------------------------------------
// Ellipses and circles

class _Fit {
  final RecognizedShape shape;

  /// Mean distance of the drawing from [shape], relative to the drawing's size.
  final double error;

  _Fit(this.shape, this.error);
}

_Fit? _fitEllipse(List<Offset> samples, double size) {
  final b = _bounds(samples);
  final c = b.center;
  var rx = b.width / 2, ry = b.height / 2;
  if (rx <= 0 || ry <= 0) return null;

  double error(double rx, double ry) {
    var sum = 0.0;
    for (final p in samples) {
      final d = p - c;
      final rho = sqrt(pow(d.dx / rx, 2) + pow(d.dy / ry, 2));
      if (rho == 0) {
        sum += min(rx, ry);
      } else {
        sum += (rho - 1).abs() / rho * d.distance; // ≈ distance to the ellipse along the ray
      }
    }
    return sum / samples.length / size;
  }

  var kind = RecognizedKind.ellipse;
  if (min(rx, ry) / max(rx, ry) >= _Tune.circleRatio) {
    kind = RecognizedKind.circle;
    // radius from the mean distance to the centre: bounds overstate it where the pen overshot
    final r = samples.map((p) => (p - c).distance).reduce((a, b) => a + b) / samples.length;
    rx = ry = r;
  }

  const n = 72;
  final points = [
    for (var i = 0; i < n; i++) c + Offset(rx * cos(2 * pi * i / n), ry * sin(2 * pi * i / n)),
  ];
  points.add(points.first);
  return _Fit(RecognizedShape(kind, points), error(rx, ry));
}

// ---------------------------------------------------------------------------------------------
// Triangles and quadrilaterals

_Fit? _fitPolygon(List<Offset> samples, double size) {
  // Start the corner search at the point farthest from the centre: almost surely a corner.
  final centroid = samples.reduce((a, b) => a + b) / samples.length.toDouble();
  var start = 0;
  for (var i = 1; i < samples.length; i++) {
    if ((samples[i] - centroid).distance > (samples[start] - centroid).distance) start = i;
  }
  final ring = [for (var i = 0; i <= samples.length; i++) samples[(start + i) % samples.length]];

  final keep = _douglasPeucker(ring, _Tune.cornerTolerance * size);
  var corners = [for (final i in keep) ring[i]]..removeLast(); // last == first
  corners = _dropWeakCorners(corners, size);
  if (corners.length != 3 && corners.length != 4) return null;

  corners = _refineCorners(corners, samples);
  if (corners.length == 4) {
    final rect = _toRectangle(corners);
    if (rect != null) {
      return _Fit(RecognizedShape(RecognizedKind.rectangle, [...rect, rect.first]), _polygonError(samples, rect, size));
    }
  }
  corners = _alignToAxis(corners);
  final kind = corners.length == 3 ? RecognizedKind.triangle : RecognizedKind.quadrilateral;
  return _Fit(RecognizedShape(kind, [...corners, corners.first]), _polygonError(samples, corners, size));
}

/// Removes corners that barely turn and merges corners joined by a very short edge.
List<Offset> _dropWeakCorners(List<Offset> corners, double size) {
  final c = [...corners];
  while (c.length > 3) {
    var weakest = 0;
    var weakestTurn = double.infinity;
    for (var i = 0; i < c.length; i++) {
      final t = _turn(c[(i - 1 + c.length) % c.length], c[i], c[(i + 1) % c.length]);
      if (t < weakestTurn) {
        weakestTurn = t;
        weakest = i;
      }
    }
    if (weakestTurn < _Tune.minTurn) {
      c.removeAt(weakest);
      continue;
    }
    var shortest = 0;
    for (var i = 1; i < c.length; i++) {
      if ((c[(i + 1) % c.length] - c[i]).distance < (c[(shortest + 1) % c.length] - c[shortest]).distance) shortest = i;
    }
    final j = (shortest + 1) % c.length;
    if ((c[j] - c[shortest]).distance >= _Tune.minEdge * size) break;
    c[shortest] = (c[shortest] + c[j]) / 2;
    c.removeAt(j);
  }
  return c;
}

/// Moves each corner to the intersection of straight lines fitted to its two edges, so rounded
/// or overshooting corners of the drawing don't pull the shape inwards.
List<Offset> _refineCorners(List<Offset> corners, List<Offset> samples) {
  final n = corners.length;
  final edgePoints = List.generate(n, (_) => <Offset>[]);
  for (final p in samples) {
    var best = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < n; i++) {
      final d = _distToSegment(p, corners[i], corners[(i + 1) % n]);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    // leave out the ends of each edge, where the pen rounds the corner
    final a = corners[best], b = corners[(best + 1) % n];
    final len = (b - a).distance;
    if ((p - a).distance > 0.15 * len && (p - b).distance > 0.15 * len) edgePoints[best].add(p);
  }

  final lines = <(Offset, Offset)?>[
    for (var i = 0; i < n; i++)
      edgePoints[i].length >= 3 ? _fitLine(edgePoints[i]) : (corners[i], corners[(i + 1) % n] - corners[i]),
  ];
  final size = Offset(_bounds(corners).width, _bounds(corners).height).distance;
  return [
    for (var i = 0; i < n; i++)
      () {
        final hit = _intersect(lines[(i - 1 + n) % n]!, lines[i]!);
        return hit != null && (hit - corners[i]).distance < 0.25 * size ? hit : corners[i];
      }(),
  ];
}

/// A perfect rectangle for four corners close to right angles, else null.
List<Offset>? _toRectangle(List<Offset> c) {
  for (var i = 0; i < 4; i++) {
    final turn = _turn(c[(i + 3) % 4], c[i], c[(i + 1) % 4]);
    if ((turn - pi / 2).abs() > _Tune.rightAngleTolerance) return null;
  }
  // Common orientation of the four edges (mod 90°), averaged on the quadrupled angle.
  var sx = 0.0, sy = 0.0;
  for (var i = 0; i < 4; i++) {
    final d = c[(i + 1) % 4] - c[i];
    final a = atan2(d.dy, d.dx) * 4;
    sx += cos(a) * d.distance;
    sy += sin(a) * d.distance;
  }
  var theta = atan2(sy, sx) / 4;
  theta = _snapAngle(theta);

  final u = Offset(cos(theta), sin(theta));
  final v = Offset(-u.dy, u.dx);
  final center = c.reduce((a, b) => a + b) / 4;
  double dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
  final us = [for (final p in c) dot(p - center, u)]..sort();
  final vs = [for (final p in c) dot(p - center, v)]..sort();
  final u0 = (us[0] + us[1]) / 2, u1 = (us[2] + us[3]) / 2;
  final v0 = (vs[0] + vs[1]) / 2, v1 = (vs[2] + vs[3]) / 2;
  return [
    center + u * u0 + v * v0,
    center + u * u1 + v * v0,
    center + u * u1 + v * v1,
    center + u * u0 + v * v1,
  ];
}

/// Rotates the polygon around its centre when one of its edges is nearly horizontal/vertical,
/// so that edge becomes exactly so (e.g. the base of a triangle).
List<Offset> _alignToAxis(List<Offset> c) {
  var bestDelta = double.infinity;
  for (var i = 0; i < c.length; i++) {
    final d = c[(i + 1) % c.length] - c[i];
    final a = atan2(d.dy, d.dx);
    final delta = _snapAngle(a) - a;
    if (delta != 0 && delta.abs() < bestDelta.abs()) bestDelta = delta;
    if (delta == 0 && _isAxis(a)) return c; // already aligned
  }
  if (bestDelta == double.infinity) return c;
  final center = c.reduce((a, b) => a + b) / c.length.toDouble();
  final cs = cos(bestDelta), sn = sin(bestDelta);
  return [
    for (final p in c)
      () {
        final d = p - center;
        return center + Offset(d.dx * cs - d.dy * sn, d.dx * sn + d.dy * cs);
      }(),
  ];
}

double _polygonError(List<Offset> samples, List<Offset> corners, double size) {
  var sum = 0.0;
  for (final p in samples) {
    var best = double.infinity;
    for (var i = 0; i < corners.length; i++) {
      best = min(best, _distToSegment(p, corners[i], corners[(i + 1) % corners.length]));
    }
    sum += best;
  }
  return sum / samples.length / size;
}

// ---------------------------------------------------------------------------------------------
// Geometry helpers

List<Offset> _dedupe(List<Offset> pts) {
  final out = <Offset>[];
  for (final p in pts) {
    if (out.isEmpty || (p - out.last).distance > 1e-6) out.add(p);
  }
  return out;
}

Rect _bounds(List<Offset> pts) {
  var l = pts.first.dx, r = l, t = pts.first.dy, b = t;
  for (final p in pts) {
    l = min(l, p.dx);
    r = max(r, p.dx);
    t = min(t, p.dy);
    b = max(b, p.dy);
  }
  return Rect.fromLTRB(l, t, r, b);
}

double _length(List<Offset> pts) {
  var sum = 0.0;
  for (var i = 1; i < pts.length; i++) {
    sum += (pts[i] - pts[i - 1]).distance;
  }
  return sum;
}

/// Cuts off where the pen went past its starting point (or started past its end) when closing.
List<Offset> _trimOvershoot(List<Offset> pts) {
  final n = pts.length;
  var end = n - 1;
  for (var i = n * 2 ~/ 3; i < n; i++) {
    if ((pts[i] - pts.first).distance < (pts[end] - pts.first).distance) end = i;
  }
  var begin = 0;
  for (var i = 0; i < n ~/ 3; i++) {
    if ((pts[i] - pts[end]).distance < (pts[begin] - pts[end]).distance) begin = i;
  }
  return pts.sublist(begin, end + 1);
}

/// [count] points evenly spaced along the closed path through [pts].
List<Offset> _resampleClosed(List<Offset> pts, int count) {
  final ring = [...pts, pts.first];
  final total = _length(ring);
  final step = total / count;
  final out = <Offset>[ring.first];
  var acc = 0.0;
  for (var i = 1; i < ring.length && out.length < count; i++) {
    var a = ring[i - 1];
    final b = ring[i];
    var seg = (b - a).distance;
    while (acc + seg >= step && out.length < count) {
      final t = (step - acc) / seg;
      a = a + (b - a) * t;
      out.add(a);
      seg = (b - a).distance;
      acc = 0;
    }
    acc += seg;
  }
  return out;
}

/// Indexes of the points kept by Douglas-Peucker simplification (first and last included).
List<int> _douglasPeucker(List<Offset> pts, double tolerance) {
  final keep = List<bool>.filled(pts.length, false);
  keep[0] = keep[pts.length - 1] = true;
  final stack = <(int, int)>[(0, pts.length - 1)];
  while (stack.isNotEmpty) {
    final (s, e) = stack.removeLast();
    var farthest = -1;
    var farthestDist = tolerance;
    for (var i = s + 1; i < e; i++) {
      final d = _distToSegment(pts[i], pts[s], pts[e]);
      if (d > farthestDist) {
        farthestDist = d;
        farthest = i;
      }
    }
    if (farthest >= 0) {
      keep[farthest] = true;
      stack.add((s, farthest));
      stack.add((farthest, e));
    }
  }
  return [for (var i = 0; i < pts.length; i++) if (keep[i]) i];
}

double _distToSegment(Offset p, Offset a, Offset b) {
  final ab = b - a;
  final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
  if (len2 == 0) return (p - a).distance;
  final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
  return (p - (a + ab * t)).distance;
}

/// How far the direction turns at [b] going a → b → c (0 = straight on, π = straight back).
double _turn(Offset a, Offset b, Offset c) {
  final d1 = b - a, d2 = c - b;
  if (d1.distance == 0 || d2.distance == 0) return 0;
  final cosT = ((d1.dx * d2.dx + d1.dy * d2.dy) / (d1.distance * d2.distance)).clamp(-1.0, 1.0);
  return acos(cosT);
}

/// Least-squares line through [pts]: a point on it and its direction.
(Offset, Offset) _fitLine(List<Offset> pts) {
  final c = pts.reduce((a, b) => a + b) / pts.length.toDouble();
  var sxx = 0.0, sxy = 0.0, syy = 0.0;
  for (final p in pts) {
    final d = p - c;
    sxx += d.dx * d.dx;
    sxy += d.dx * d.dy;
    syy += d.dy * d.dy;
  }
  final angle = 0.5 * atan2(2 * sxy, sxx - syy);
  return (c, Offset(cos(angle), sin(angle)));
}

Offset? _intersect((Offset, Offset) l1, (Offset, Offset) l2) {
  final (p, r) = l1;
  final (q, s) = l2;
  final cross = r.dx * s.dy - r.dy * s.dx;
  if (cross.abs() < 1e-9) return null;
  final qp = q - p;
  final t = (qp.dx * s.dy - qp.dy * s.dx) / cross;
  return p + r * t;
}

bool _isAxis(double angle) {
  final m = angle % (pi / 2);
  return m.abs() < 1e-9 || (m - pi / 2).abs() < 1e-9;
}

/// [angle] moved onto the nearest multiple of 90° when within [_Tune.axisSnap] of it.
double _snapAngle(double angle) {
  final nearest = (angle / (pi / 2)).roundToDouble() * (pi / 2);
  return (angle - nearest).abs() < _Tune.axisSnap ? nearest : angle;
}
