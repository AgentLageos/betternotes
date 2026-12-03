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
///
/// Nothing changes a stroke after pen-up: what was drawn is what stays.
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
}

/// Stylus pressure normalized to 0..1 from the device's reported range.
double normalizedPressure(double pressure, double min, double max) =>
    max > min ? ((pressure - min) / (max - min)).clamp(0.0, 1.0) : pressure.clamp(0.0, 1.0);
