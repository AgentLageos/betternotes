import 'dart:developer' show Timeline;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Measurement build for zooming and scrolling (R9-07). Off unless the app is built with
/// `--dart-define=BN_MEASURE=true`; then it prints lines prefixed `bn_measure:` (read them with
/// `adb logcat | grep bn_measure`). Times are ms on the monotonic clock that frame timings use, so
/// all lines can be correlated.
///
/// Logged: gestures (start, end with velocity, fling start / end / interruption), every frame over
/// budget and every gap between frames while a gesture or fling is running, one summary per second
/// with frames and widget builds, page window changes, page loads and saves.
class PerfLog {
  PerfLog._();

  static const bool enabled = bool.fromEnvironment('BN_MEASURE');

  static double now() => Timeline.now / 1000;
  static String _t(double ms) => ms.toStringAsFixed(1);

  static bool _started = false;

  /// Starts the frame logging (once).
  static void start() {
    if (!enabled || _started) return;
    _started = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    print('bn_measure: ${_t(now())} start, refresh ${_refreshRate().toStringAsFixed(0)} Hz');
  }

  static void log(String message) {
    if (!enabled) return;
    print('bn_measure: ${_t(now())} $message');
  }

  // ---------------------------------------------------------------- interaction state

  static bool _gesture = false;
  static bool _fling = false;
  static double _activeUntil = 0;

  /// A gesture or fling ran at [time] (or until shortly before), so gaps between frames count.
  static bool _activeAt(double time) => _gesture || _fling || time <= _activeUntil;

  static void gestureStart(int pointers, {required bool flingInterrupted, double flingElapsed = 0, double flingDuration = 0}) {
    if (!enabled) return;
    _gesture = true;
    if (flingInterrupted) {
      log('fling interrupted by gesture after ${_t(flingElapsed)} of ${_t(flingDuration)} ms');
      _fling = false;
    }
    log('gesture start, pointers $pointers');
  }

  static void gestureEnd(String type, Offset velocity, double scaleVelocity) {
    if (!enabled) return;
    _gesture = false;
    _activeUntil = now() + 100;
    log('gesture end ($type), velocity ${velocity.dx.toStringAsFixed(0)},${velocity.dy.toStringAsFixed(0)} '
        'px/s (${velocity.distance.toStringAsFixed(0)}), scale velocity ${scaleVelocity.toStringAsFixed(2)}');
  }

  static void flingStart(String kind, String target, double durationMs) {
    if (!enabled) return;
    _fling = true;
    log('fling start ($kind) to $target in ${_t(durationMs)} ms');
  }

  static void flingEnd(String kind) {
    if (!enabled || !_fling) return;
    _fling = false;
    _activeUntil = now() + 100;
    log('fling end ($kind)');
  }

  // ---------------------------------------------------------------- counters per second

  static final Map<String, int> _counts = {};

  /// Counts [name] (e.g. a widget build) for the per-second summary.
  static void count(String name) {
    if (!enabled) return;
    _counts[name] = (_counts[name] ?? 0) + 1;
  }

  // ---------------------------------------------------------------- frames

  static double _refreshRate() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    final rate = views.isEmpty ? 0.0 : views.first.display.refreshRate;
    return rate > 0 ? rate : 60;
  }

  static double? _lastVsync;
  static double _secondStart = 0;
  static int _frames = 0;
  static int _slowFrames = 0;
  static double _maxGap = 0;
  static double _maxBuild = 0;
  static double _maxRaster = 0;

  static void _onTimings(List<ui.FrameTiming> timings) {
    final budget = 1000 / _refreshRate();
    for (final t in timings) {
      final vsync = t.timestampInMicroseconds(ui.FramePhase.vsyncStart) / 1000;
      final build = t.buildDuration.inMicroseconds / 1000;
      final raster = t.rasterDuration.inMicroseconds / 1000;
      final total = t.totalSpan.inMicroseconds / 1000;

      if (vsync - _secondStart >= 1000) {
        _summary();
        _secondStart = vsync;
      }
      _frames++;
      if (build > _maxBuild) _maxBuild = build;
      if (raster > _maxRaster) _maxRaster = raster;

      final slow = build > budget || raster > budget;
      if (slow) {
        _slowFrames++;
        print('bn_measure: frame at ${_t(vsync)} build ${_t(build)} raster ${_t(raster)} total ${_t(total)} ms');
      }
      final last = _lastVsync;
      if (last != null && _activeAt(last)) {
        final gap = vsync - last;
        if (gap > _maxGap) _maxGap = gap;
        if (gap > 1.5 * budget) {
          print('bn_measure: gap ${_t(gap)} ms before frame at ${_t(vsync)} (${(gap / budget - 1).round()} frames missed)');
        }
      }
      _lastVsync = vsync;
    }
  }

  static void _summary() {
    if (_frames == 0 && _counts.isEmpty) return;
    final counts = _counts.entries.map((e) => '${e.key} ${e.value}').join(', ');
    print('bn_measure: second at ${_t(_secondStart)}: frames $_frames, over budget $_slowFrames, '
        'max gap ${_t(_maxGap)}, max build ${_t(_maxBuild)}, max raster ${_t(_maxRaster)} ms'
        '${counts.isEmpty ? '' : '; $counts'}');
    _frames = 0;
    _slowFrames = 0;
    _maxGap = 0;
    _maxBuild = 0;
    _maxRaster = 0;
    _counts.clear();
  }
}
