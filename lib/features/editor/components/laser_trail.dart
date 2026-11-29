import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../models/page/point.dart';
import '../models/page/stroke.dart';
import '../models/tools/laser_tool.dart';

/// One laser stroke as painted: drawn opaque into a layer of [opacity]; the white core on top in
/// its own layer of [coreOpacity] (R10-04, decided with the project owner 2026-11-29).
class LaserTrace {
  final Stroke stroke;
  final double opacity;
  final double coreOpacity;

  const LaserTrace(this.stroke, this.opacity, this.coreOpacity);
}

/// The laser strokes of one page and their fade-out. The fade is computed from the time on every
/// frame while a stroke fades (smooth instead of steps), and the white core fades out faster than
/// the stroke ([coreFadeShare]), so the stroke turns fully red before it disappears.
class LaserTrail {
  LaserTrail({required this.onChanged, int Function()? clock}) : _now = clock ?? _defaultClock;

  /// Called when the trail looks different (new point, every frame of a fade, stroke removed).
  final VoidCallback onChanged;

  /// The strokes; the last one is the stroke being drawn (empty between strokes).
  final List<Stroke> strokes = [];

  /// Share of the fade after which the white core is gone.
  static const coreFadeShare = 0.5;

  /// The stroke stays fully visible for this share of [LaserTool.fadeOutDuration] (seconds) after
  /// pen-up, then fades out over [fadeShare] of it (the timing of the old stepwise fade).
  static const holdShare = 0.1;
  static const fadeShare = 0.45;

  static final Stopwatch _stopwatch = Stopwatch()..start();
  static int _defaultClock() => _stopwatch.elapsedMilliseconds;
  final int Function() _now;

  /// Fade start and end (ms on [_now]) per strokeID.
  final Map<int, ({int start, int end})> _fades = {};

  bool _frameScheduled = false;
  Timer? _wakeUp;
  bool _disposed = false;

  /// Adds a pen position to the stroke being drawn (or moves its only point without a trail).
  void addPoint(Color color, PointModel point, LaserTool tool) {
    if (strokes.isEmpty) {
      strokes.add(Stroke(color: color, width: -1, points: [point]));
    } else if (strokes.last.points.isEmpty) {
      strokes.last.points.add(point);
    } else if (tool.leaveTrail &&
        (point.pos - strokes.last.points.last.pos).distance > strokes.last.points.last.width * 0.1) {
      strokes.last.points.add(point);        //only when the gap exceeds a minimum distance
    } else if (!tool.leaveTrail) {
      strokes.last.points.last = strokes.last.points.last.copyWith(pos: point.pos);
    }
    onChanged();
  }

  /// Pen-up: the stroke starts fading (or disappears at once without fade-out); the next pen-down
  /// starts a new stroke.
  void finish(Color color, LaserTool tool) {
    if (strokes.isEmpty) return;
    if (tool.fadeOut) {
      final now = _now();
      final start = now + (tool.fadeOutDuration * holdShare * 1000).round();
      final end = start + (tool.fadeOutDuration * fadeShare * 1000).round();
      _fades[strokes.last.strokeID] = (start: start, end: end);
      _tick();
    } else {
      strokes.removeLast();
      onChanged();
    }
    strokes.add(Stroke(color: color, width: -1, points: []));
  }

  /// The strokes with their opacities at this moment.
  List<LaserTrace> traces() {
    final now = _now();
    return [
      for (final stroke in strokes)
        if (stroke.points.isNotEmpty) _trace(stroke, now),
    ];
  }

  LaserTrace _trace(Stroke stroke, int now) {
    final fade = _fades[stroke.strokeID];
    if (fade == null || now <= fade.start) return LaserTrace(stroke, 1, 1);
    final t = ((now - fade.start) / (fade.end - fade.start)).clamp(0.0, 1.0);
    return LaserTrace(stroke, 1 - t, (1 - t / coreFadeShare).clamp(0.0, 1.0));
  }

  /// Removes faded strokes, then repaints on every frame while a stroke fades; while strokes only
  /// wait for their fade to start, sleeps until then.
  void _tick() {
    if (_disposed) return;
    final now = _now();
    final done = {for (final e in _fades.entries) if (e.value.end <= now) e.key};
    if (done.isNotEmpty) {
      strokes.removeWhere((s) => done.contains(s.strokeID));
      _fades.removeWhere((id, _) => done.contains(id));
    }
    onChanged();

    _wakeUp?.cancel();
    _wakeUp = null;
    if (_fades.values.any((f) => f.start <= now)) {
      _scheduleFrame();
    } else if (_fades.isNotEmpty) {
      final next = _fades.values.map((f) => f.start).reduce((a, b) => a < b ? a : b);
      _wakeUp = Timer(Duration(milliseconds: next - now), _tick);
    }
  }

  void _scheduleFrame() {
    if (_frameScheduled) return;
    _frameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameScheduled = false;
      _tick();
    });
  }

  void dispose() {
    _disposed = true;
    _wakeUp?.cancel();
  }
}
