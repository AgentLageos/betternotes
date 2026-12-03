import 'dart:math' as math;
import 'dart:ui';

import '../models/page/point.dart';

/// Widths of the fountain pen from stylus pressure.
///
/// - **Pressure curve:** the width goes from [minRatio] to [maxRatio] of the chosen width along
///   `pressure^curve`, so light writing stays visible and the middle of the pressure range (where
///   most writing happens) gets more of the variation.
/// - **Smoothing over distance:** the width follows the pressure with an exponential filter over
///   the distance moved ([smoothingLength]), not per input point. Before, each point could change
///   by at most 0.1 mm, so the result depended on the writing speed (point density) and the pen
///   width: thin pens jumped, thick pens hardly reacted.
/// - **Tapered end:** at pen-up the last bit of the stroke narrows ([taperEnd]) like ink leaving
///   the nib, instead of stopping at whatever the last pressure was.
class FountainPen {
  static const minRatio = 0.35;
  static const maxRatio = 1.5;
  static const curve = 0.8;

  /// The width at full pressure without smoothing.
  static double targetWidth(double width, double pressure) =>
      width * (minRatio + (maxRatio - minRatio) * math.pow(pressure.clamp(0.0, 1.0), curve));

  /// Distance (mm) over which the width moves ~63 % of the way to a new pressure's width.
  static double smoothingLength(double width) => math.max(0.4, width * 1.5);

  /// Width of the next point at [pos] with [pressure] (0..1) after [previous] (null: first point).
  static double nextWidth(double width, double pressure, PointModel? previous, Offset pos) {
    final target = targetWidth(width, pressure);
    if (previous == null) return target;
    final d = (pos - previous.pos).distance;
    final a = 1 - math.exp(-d / smoothingLength(width));
    return previous.width + (target - previous.width) * a;
  }

  /// Share of the width left at the very end of a taper.
  static const taperTo = 0.45;

  /// [points] with the last part narrowing to [taperTo] of its width: over 2.5 × the pen
  /// [width], at most a fifth of the stroke. Strokes shorter than twice the width (dots, commas)
  /// stay as they are.
  static List<PointModel> taperEnd(List<PointModel> points, double width) {
    if (points.length < 3) return points;
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += (points[i].pos - points[i - 1].pos).distance;
    }
    if (total < 2 * width) return points;
    final taper = math.min(2.5 * width, total * 0.2);
    final out = [...points];
    var fromEnd = 0.0;
    for (var i = points.length - 1; i >= 0; i--) {
      if (i < points.length - 1) fromEnd += (points[i + 1].pos - points[i].pos).distance;
      if (fromEnd >= taper) break;
      final t = fromEnd / taper; // 0 at the end, 1 where the taper starts
      final factor = taperTo + (1 - taperTo) * math.sqrt(t);
      out[i] = PointModel(pos: points[i].pos, width: points[i].width * factor);
    }
    return out;
  }
}

/// Stylus pressure normalized to 0..1 from the device's reported range.
double normalizedPressure(double pressure, double min, double max) =>
    max > min ? ((pressure - min) / (max - min)).clamp(0.0, 1.0) : pressure.clamp(0.0, 1.0);
