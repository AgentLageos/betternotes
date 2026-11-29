import 'dart:math';
import 'dart:ui';

import '../models/page/point.dart';
import '../models/page/stroke.dart';
import '../models/tools/line_tool.dart';

/// The handles of a [LineCurve] (ET-03).
enum CurveHandle {
  /// End points: drag to extend, shorten or turn the line.
  start,
  end,

  /// Sine/zigzag: on the first crest, dragged across the line.
  amplitude,

  /// Sine/zigzag: at the end of the first wave on the axis, dragged along the line.
  period,

  /// Dashed/dotted: beside the start, dragged along the line (pattern length).
  spacing,

  /// The curve itself: drag to move it.
  body,
}

/// A line drawn with the line tool that stays editable after pen-up (ET-03): sine and zigzag
/// curves and dashed or dotted lines get handles until the user taps next to them; then
/// [toStroke] is committed as a plain shape stroke. Immutable; page coordinates in mm.
class LineCurve {
  final LineType type;
  final LineStyle style;
  final Offset start;
  final Offset end;

  /// Sine/zigzag: height of a crest (sign flips the wave) and length of one wave.
  final double amplitude;
  final double period;

  /// Dashed: dash length and gap. Dotted: distance between dots.
  final double dashOn;
  final double dashOff;
  final double dotSpacing;

  final Color color;
  final double width;

  const LineCurve({
    required this.type,
    required this.style,
    required this.start,
    required this.end,
    required this.amplitude,
    required this.period,
    required this.dashOn,
    required this.dashOff,
    required this.dotSpacing,
    required this.color,
    required this.width,
  });

  /// A new curve at [at] with the tool's last values.
  factory LineCurve.start(LineTool tool, Offset at, Color color, double width) => LineCurve(
        type: tool.line,
        style: tool.style,
        start: at,
        end: at,
        amplitude: tool.amplitude,
        period: tool.period,
        dashOn: tool.dashOn,
        dashOff: tool.dashOff,
        dotSpacing: tool.dotSpacing,
        color: color,
        width: width,
      );

  /// Whether lines of this tool get handles after drawing (curves, dashed and dotted lines).
  static bool editable(LineTool tool) =>
      tool.line == LineType.sine || tool.line == LineType.zigzag || tool.style != LineStyle.solid;

  bool get _wave => type == LineType.sine || type == LineType.zigzag;

  LineCurve copyWith({Offset? start, Offset? end, double? amplitude, double? period, double? dashOn, double? dashOff, double? dotSpacing}) =>
      LineCurve(
        type: type,
        style: style,
        start: start ?? this.start,
        end: end ?? this.end,
        amplitude: amplitude ?? this.amplitude,
        period: period ?? this.period,
        dashOn: dashOn ?? this.dashOn,
        dashOff: dashOff ?? this.dashOff,
        dotSpacing: dotSpacing ?? this.dotSpacing,
        color: color,
        width: width,
      );

  /// The tool with this curve's amplitude, period and spacing (remembered for the next curve).
  LineTool rememberIn(LineTool tool) =>
      tool.copyWith(amplitude: amplitude, period: period, dashOn: dashOn, dashOff: dashOff, dotSpacing: dotSpacing);

  double get length => (end - start).distance;

  /// Unit vector along the line (x axis if it has no length yet) and its normal.
  Offset get axis {
    final d = end - start;
    final l = d.distance;
    return l < 1e-9 ? const Offset(1, 0) : d / l;
  }

  Offset get normal => Offset(-axis.dy, axis.dx);

  Offset _at(double along, double across) => start + axis * along + normal * across;

  /// The points of the line (before dashing).
  List<Offset> points() {
    final l = length;
    switch (type) {
      case LineType.sine:
        // Fine enough that the polyline stays smooth at the maximum zoom (32 steps per wave).
        final steps = max(1, min(4000, (l / period * 32).ceil()));
        return [for (var i = 0; i <= steps; i++) _at(l * i / steps, amplitude * sin(2 * pi * (l * i / steps) / period))];
      case LineType.zigzag:
        final result = [start];
        // Corners at a quarter wave, then every half wave, alternating up and down.
        var k = 0;
        for (var x = period / 4; x < l; x += period / 2, k++) {
          result.add(_at(x, k.isEven ? amplitude : -amplitude));
        }
        result.add(_at(l, _triangle(l)));
        return result;
      case LineType.arrow:
        final head = 5 * width;
        final base = end - axis * head;
        return [start, end, base + normal * head, end, base - normal * head];
      case LineType.line:
        return [start, end];
    }
  }

  /// Zigzag height at [x] along the line.
  double _triangle(double x) {
    final phase = (x / period) % 1.0; // 0..1
    final v = phase < 0.25 ? phase * 4 : (phase < 0.75 ? 2 - phase * 4 : phase * 4 - 4);
    return amplitude * v;
  }

  StrokeDash? get dash => switch (style) {
        LineStyle.solid => null,
        LineStyle.dashed => StrokeDash(on: dashOn, off: dashOff, solidFrom: _solidFrom),
        // The gap is measured between the dots' centres.
        LineStyle.dotted => StrokeDash(on: 0, off: dotSpacing, solidFrom: _solidFrom),
      };

  /// Arrows keep their head solid; everything else is dashed to the end.
  int get _solidFrom => type == LineType.arrow ? 2 : 1 << 30;

  Stroke toStroke({int? strokeID}) => Stroke(
        color: color,
        width: -1,
        strokeID: strokeID,
        kind: StrokeKind.shape, // straight segments (sine curves are fine enough as a polyline)
        dash: dash,
        points: [for (final p in points()) PointModel(pos: p, width: width)],
      );

  /// Distance of the spacing handle beside the line.
  static const double _spacingOffset = 4;

  double get _patternLength => style == LineStyle.dotted ? dotSpacing : dashOn + dashOff;

  /// The handles and where they are.
  Map<CurveHandle, Offset> handles() => {
        CurveHandle.start: start,
        CurveHandle.end: end,
        if (_wave) CurveHandle.amplitude: _at(period / 4, amplitude),
        if (_wave) CurveHandle.period: _at(period, 0),
        if (style != LineStyle.solid) CurveHandle.spacing: _at(_patternLength, -(amplitude.abs() * (_wave ? 1 : 0) + _spacingOffset)),
      };

  /// The handle at [pos] within [radius] (closest first), the body if [pos] is on the curve, or
  /// null (next to it).
  CurveHandle? hit(Offset pos, double radius) {
    CurveHandle? best;
    var bestDistance = radius;
    handles().forEach((handle, at) {
      final d = (pos - at).distance;
      if (d <= bestDistance) {
        best = handle;
        bestDistance = d;
      }
    });
    if (best != null) return best;
    return _onCurve(pos, radius) ? CurveHandle.body : null;
  }

  bool _onCurve(Offset pos, double radius) {
    final pts = points();
    final tolerance = radius + width / 2;
    for (var i = 1; i < pts.length; i++) {
      if (_segmentDistance(pos, pts[i - 1], pts[i]) <= tolerance) return true;
    }
    return pts.length == 1 && (pos - pts.first).distance <= tolerance;
  }

  static double _segmentDistance(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final l2 = ab.dx * ab.dx + ab.dy * ab.dy;
    final t = l2 == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  /// Smallest wave length and pattern length (mm); dots never touch.
  double get _minPeriod => max(2.0, width * 3);
  double get _minPattern => max(0.5, width * 1.5);

  /// The curve after dragging [handle] by [moved] since the drag started (this curve is the one
  /// from the start of the drag, so small moves add up and snapping doesn't swallow them). With
  /// [grid] (mm) the end points snap to the grid, and moving the curve moves it in grid steps.
  LineCurve drag(CurveHandle handle, Offset moved, {double? grid}) {
    Offset snap(Offset p) => grid == null || grid <= 0
        ? p
        : Offset((p.dx / grid).roundToDouble() * grid, (p.dy / grid).roundToDouble() * grid);
    double along(Offset p) => (p - start).dx * axis.dx + (p - start).dy * axis.dy;
    double across(Offset p) => (p - start).dx * normal.dx + (p - start).dy * normal.dy;
    final target = (handles()[handle] ?? start) + moved;
    switch (handle) {
      case CurveHandle.start:
        return copyWith(start: snap(start + moved));
      case CurveHandle.end:
        return copyWith(end: snap(end + moved));
      case CurveHandle.body:
        final step = snap(start + moved) - start;
        return copyWith(start: start + step, end: end + step);
      case CurveHandle.amplitude:
        return copyWith(amplitude: across(target).clamp(-100.0, 100.0));
      case CurveHandle.period:
        return copyWith(period: max(_minPeriod, along(target)));
      case CurveHandle.spacing:
        final pattern = max(_minPattern, along(target));
        if (style == LineStyle.dotted) return copyWith(dotSpacing: max(pattern, width * 1.5));
        final ratio = dashOn / (dashOn + dashOff);
        return copyWith(dashOn: pattern * ratio, dashOff: pattern * (1 - ratio));
    }
  }
}
