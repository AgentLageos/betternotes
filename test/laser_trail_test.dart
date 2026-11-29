import 'package:betternotes/features/editor/components/laser_trail.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/tools/laser_tool.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Laser fade (R10-04): smooth, computed from the time; the core is gone halfway through the fade.
void main() {
  late int now;
  late int changes;
  late LaserTrail trail;
  final tool = LaserTool(fadeOutDuration: 4);      //hold 400 ms, fade 1800 ms

  void draw(List<Offset> positions) {
    for (final pos in positions) {
      trail.addPoint(Colors.red, PointModel(pos: pos, width: 1), tool);
    }
    trail.finish(Colors.red, tool);
  }

  setUp(() {
    now = 0;
    changes = 0;
  });

  testWidgets('a stroke holds, fades smoothly with the core first, then is removed', (tester) async {
    trail = LaserTrail(onChanged: () => changes++, clock: () => now);
    draw([const Offset(0, 0), const Offset(10, 0), const Offset(20, 0)]);

    (double, double) at(int ms) {
      now = ms;
      final trace = trail.traces().single;
      return (trace.opacity, trace.coreOpacity);
    }

    expect(at(0), (1.0, 1.0));
    expect(at(400), (1.0, 1.0));                   //end of the hold
    expect(at(400 + 450), (0.75, 0.5));            //a quarter of the fade
    expect(at(400 + 900), (0.5, 0.0));             //halfway: core gone, stroke fully red
    final (opacity, core) = at(400 + 1350);
    expect(opacity, closeTo(0.25, 1e-9));
    expect(core, 0.0);

    // Removed on the first frame after the fade ended (frames run while it fades).
    now = 400;
    await tester.pump(const Duration(milliseconds: 500));     //wake-up timer at the fade start
    now = 2300;
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(trail.traces(), isEmpty);
    expect(changes, greaterThan(3));
    trail.dispose();
  });

  testWidgets('without fade-out the stroke disappears at pen-up', (tester) async {
    trail = LaserTrail(onChanged: () => changes++, clock: () => now);
    final noFade = LaserTool(fadeOut: false);
    trail.addPoint(Colors.red, PointModel(pos: Offset.zero, width: 1), noFade);
    trail.addPoint(Colors.red, PointModel(pos: const Offset(5, 0), width: 1), noFade);
    expect(trail.traces().single.stroke.points.length, 2);
    trail.finish(Colors.red, noFade);
    expect(trail.traces(), isEmpty);
    trail.dispose();
  });

  testWidgets('a new stroke while the previous one fades is a separate stroke', (tester) async {
    trail = LaserTrail(onChanged: () => changes++, clock: () => now);
    draw([const Offset(0, 0), const Offset(10, 0)]);
    now = 1000;
    trail.addPoint(Colors.red, PointModel(pos: const Offset(50, 50), width: 1), tool);
    final traces = trail.traces();
    expect(traces.length, 2);
    expect(traces.first.opacity, lessThan(1));
    expect(traces.last.opacity, 1.0);
    expect(traces.last.stroke.points.single.pos, const Offset(50, 50));
    trail.dispose();
  });
}
