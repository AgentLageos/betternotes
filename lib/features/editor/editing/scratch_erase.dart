import 'dart:math' as math;
import 'dart:ui';

import '../models/page/stroke.dart';
import 'partial_erase.dart';

/// Scratch to erase of the pen tool: a pen stroke scribbled back and forth over existing strokes
/// erases them instead of being drawn. Only strokes that lie mostly inside the scribble's area and
/// that it touches go (a long line crossing the scribble stays); a scribble that erases nothing is
/// kept as ink, so writing (an "m", a "w") on empty paper is never lost.

/// Tunables.
class _Tune {
  /// Scribbles smaller than this (mm, along their swing direction) are writing, not a scratch.
  static const minExtent = 2.0;

  /// Points at least, to be a scratch.
  static const minPoints = 8;

  /// A change of direction counts once the pen went back this share of the extent along the axis.
  static const swingShare = 0.35;

  /// Changes of direction a scratch has at least (4 = back and forth two and a half times).
  static const minReversals = 4;

  /// Share of a stroke's points inside the scribble's area for it to be erased.
  static const coveredShare = 0.6;

  /// Touch radius (mm) at least, so a thin pen still erases what it scribbles over.
  static const minRadius = 0.3;
}

/// Whether [points] (page coordinates, mm) are a scribble: many back-and-forth swings along one
/// direction, either the long axis of the drawing or across it (a zigzag over a word).
bool isScratch(List<Offset> points) {
  if (points.length < _Tune.minPoints) return false;
  final (u, v) = _axes(points);
  return _reversals(points, u) >= _Tune.minReversals || _reversals(points, v) >= _Tune.minReversals;
}

/// The strokes of [strokes] that the pen stroke [scratch] drawn [width] wide erases, or null if
/// [scratch] is no scribble or covers nothing (then it is ordinary ink).
List<Stroke>? scratchedStrokes(List<Offset> scratch, double width, Iterable<Stroke> strokes) {
  if (!isScratch(scratch)) return null;
  final (u, v) = _axes(scratch);
  final pad = width / 2;
  var minU = double.infinity, maxU = -double.infinity, minV = double.infinity, maxV = -double.infinity;
  for (final p in scratch) {
    final pu = _dot(p, u), pv = _dot(p, v);
    minU = math.min(minU, pu);
    maxU = math.max(maxU, pu);
    minV = math.min(minV, pv);
    maxV = math.max(maxV, pv);
  }
  bool inArea(Offset p) {
    final pu = _dot(p, u), pv = _dot(p, v);
    return pu >= minU - pad && pu <= maxU + pad && pv >= minV - pad && pv <= maxV + pad;
  }

  // the scribble's path in steps of at most half the touch radius (no gaps on fast swings)
  final radius = math.max(width / 2, _Tune.minRadius);
  final path = <Offset>[];
  Offset? previous;
  for (final p in scratch) {
    path.addAll(eraserSteps(previous, p, radius));
    previous = p;
  }
  var bounds = Rect.fromPoints(scratch.first, scratch.first);
  for (final p in scratch) {
    bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
  }
  bounds = bounds.inflate(radius);

  final erased = <Stroke>[];
  for (final stroke in strokes) {
    if (stroke.points.isEmpty) continue;
    if (!bounds.overlaps(stroke.getStrokeBounds())) continue;
    final inside = stroke.points.where((p) => inArea(p.pos)).length;
    if (inside < stroke.points.length * _Tune.coveredShare) continue;
    // small pieces between the swings (an i's dot) go when they lie wholly inside
    if (inside == stroke.points.length || path.any((c) => eraserTouches(stroke, c, radius))) {
      erased.add(stroke);
    }
  }
  return erased.isEmpty ? null : erased;
}

/// Unit vectors along the main direction of [points] and across it.
(Offset, Offset) _axes(List<Offset> points) {
  var cx = 0.0, cy = 0.0;
  for (final p in points) {
    cx += p.dx;
    cy += p.dy;
  }
  cx /= points.length;
  cy /= points.length;
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (final p in points) {
    final dx = p.dx - cx, dy = p.dy - cy;
    sxx += dx * dx;
    syy += dy * dy;
    sxy += dx * dy;
  }
  final angle = 0.5 * math.atan2(2 * sxy, sxx - syy);
  final u = Offset(math.cos(angle), math.sin(angle));
  return (u, Offset(-u.dy, u.dx));
}

double _dot(Offset p, Offset axis) => p.dx * axis.dx + p.dy * axis.dy;

/// How often [points] change direction along [axis], counting only swings of at least
/// [_Tune.swingShare] of their extent along it (jitter doesn't count).
int _reversals(List<Offset> points, Offset axis) {
  final values = [for (final p in points) _dot(p, axis)];
  final extent = values.reduce(math.max) - values.reduce(math.min);
  if (extent < _Tune.minExtent) return 0;
  final swing = extent * _Tune.swingShare;
  var reversals = 0;
  var direction = 0; // 0 until the first swing, then +1 / -1
  var extreme = values.first;
  for (final x in values.skip(1)) {
    if (direction >= 0 && x > extreme || direction <= 0 && x < extreme) {
      if (direction == 0 && (x - extreme).abs() >= swing) {
        direction = x > extreme ? 1 : -1;
        extreme = x;
      } else if (direction != 0) {
        extreme = x;
      }
    } else if ((x - extreme).abs() >= swing) {
      if (direction != 0) reversals++;
      direction = x > extreme ? 1 : -1;
      extreme = x;
    }
  }
  return reversals;
}
