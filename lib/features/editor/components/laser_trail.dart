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

/// The laser strokes of one page and how they disappear ([LaserEnd], per tool):
/// - **fade:** computed from the time on every frame (smooth instead of steps); the white core
///   fades out faster than the stroke ([coreFadeShare]), so the stroke turns into its colour
///   before it disappears.
/// - **trail:** every point disappears [LaserTool.fadeOutDuration] after it was drawn, already
///   while drawing; the pen position itself stays while the pen is down.
/// - **instant:** the stroke disappears at pen-up.
class LaserTrail {
  LaserTrail({required this.onChanged, int Function()? clock}) : _now = clock ?? _defaultClock;

  /// Called when the trail looks different (new point, every frame of a fade or trail, removal).
  final VoidCallback onChanged;

  /// The strokes; the last one is the stroke being drawn (empty between strokes).
  final List<Stroke> strokes = [];

  /// Share of the fade after which the white core is gone.
  static const coreFadeShare = 0.5;

  /// Fade mode: the stroke stays fully visible for this share of [LaserTool.fadeOutDuration]
  /// (seconds) after pen-up, then fades out over [fadeShare] of it (the timing of the old
  /// stepwise fade).
  static const holdShare = 0.1;
  static const fadeShare = 0.45;

  static final Stopwatch _stopwatch = Stopwatch()..start();
  static int _defaultClock() => _stopwatch.elapsedMilliseconds;
  final int Function() _now;

  /// Fade start and end (ms on [_now]) per strokeID (fade mode, after pen-up).
  final Map<int, ({int start, int end})> _fades = {};

  /// Trail mode, per strokeID: when each point was drawn (parallel to the stroke's points) and
  /// how long a point stays (ms).
  final Map<int, ({List<int> times, int lifetime})> _trails = {};

  /// Strokes whose pen is up (their last point may disappear too).
  final Set<int> _finished = {};

  bool _frameScheduled = false;
  Timer? _wakeUp;
  bool _disposed = false;

  /// Whether the last point of the stroke being drawn is the provisional pen tip.
  bool _tipProvisional = false;

  /// Adds a pen position to the stroke being drawn (or moves its only point without a trail).
  void addPoint(Color color, PointModel point, LaserTool tool) {
    if (strokes.isEmpty) strokes.add(Stroke(color: color, width: -1, points: []));
    final stroke = strokes.last;
    final points = stroke.points;
    final trail = tool.end == LaserEnd.trail
        ? _trails[stroke.strokeID] ??= (times: <int>[], lifetime: (tool.fadeOutDuration * 1000).round())
        : null;
    final now = _now();

    if (points.isNotEmpty && !tool.leaveTrail) {
      points.last = points.last.copyWith(pos: point.pos);
      if (trail != null) trail.times.last = now;
    } else {
      // A position closer than a minimum gap to the last point only moves the tip (replaced by
      // the next one), so the trail always reaches the pen.
      if (_tipProvisional && points.isNotEmpty) {
        points.removeLast();
        trail?.times.removeLast();
      }
      _tipProvisional = points.isNotEmpty && (point.pos - points.last.pos).distance <= points.last.width * 0.1;
      points.add(point);
      trail?.times.add(now);
    }
    onChanged();
    if (trail != null) _scheduleFrame();
  }

  /// Pen-up: the stroke starts to disappear; the next pen-down starts a new stroke.
  void finish(Color color, LaserTool tool) {
    if (strokes.isEmpty) return;
    final stroke = strokes.last;
    _tipProvisional = false;
    _finished.add(stroke.strokeID);
    switch (tool.end) {
      case LaserEnd.fade:
        final start = _now() + (tool.fadeOutDuration * holdShare * 1000).round();
        final end = start + (tool.fadeOutDuration * fadeShare * 1000).round();
        _fades[stroke.strokeID] = (start: start, end: end);
        _tick();
      case LaserEnd.trail:
        _tick();
      case LaserEnd.instant:
        _forget(stroke.strokeID);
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

  void _forget(int strokeID) {
    _fades.remove(strokeID);
    _trails.remove(strokeID);
    _finished.remove(strokeID);
  }

  /// Removes faded strokes and expired trail points, then repaints on every frame while a stroke
  /// fades or a trail shrinks; while strokes only wait for their fade to start, sleeps until then.
  void _tick() {
    if (_disposed) return;
    final now = _now();

    final gone = <int>{for (final e in _fades.entries) if (e.value.end <= now) e.key};
    for (final e in _trails.entries) {
      final stroke = strokes.where((s) => s.strokeID == e.key).firstOrNull;
      if (stroke == null) continue;
      final times = e.value.times;
      // While the pen is down, the pen position stays.
      final keepLast = !_finished.contains(e.key) ? 1 : 0;
      var expired = 0;
      while (expired < times.length - keepLast && times[expired] + e.value.lifetime <= now) {
        expired++;
      }
      if (expired > 0) {
        stroke.points.removeRange(0, expired);
        times.removeRange(0, expired);
      }
      if (stroke.points.isEmpty && _finished.contains(e.key)) gone.add(e.key);
    }
    if (gone.isNotEmpty) {
      strokes.removeWhere((s) => gone.contains(s.strokeID));
      gone.forEach(_forget);
    }
    onChanged();

    _wakeUp?.cancel();
    _wakeUp = null;
    final shrinking = _trails.entries.any((e) =>
        e.value.times.length > (_finished.contains(e.key) ? 0 : 1));
    if (shrinking || _fades.values.any((f) => f.start <= now)) {
      _scheduleFrame();
    } else if (_fades.isNotEmpty) {
      final next = _fades.values.map((f) => f.start).reduce((a, b) => a < b ? a : b);
      _wakeUp = Timer(Duration(milliseconds: next - now), _tick);
    }
  }

  void _scheduleFrame() {
    if (_frameScheduled || _disposed) return;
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
