import 'package:frognotes/features/editor/components/laser_trail.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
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
    final noFade = LaserTool(end: LaserEnd.instant);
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

  testWidgets('trail: points vanish from the first one onwards, the pen position stays while drawing',
      (tester) async {
    trail = LaserTrail(onChanged: () => changes++, clock: () => now);
    final trailTool = LaserTool(end: LaserEnd.trail, fadeOutDuration: 1);      //each point stays 1 s
    List<Offset> visible() => [for (final p in trail.traces().single.stroke.points) p.pos];

    for (var i = 0; i < 5; i++) {
      now = i * 300;                     //points at 0, 300, 600, 900, 1200 ms
      trail.addPoint(Colors.red, PointModel(pos: Offset(i * 10.0, 0), width: 1), trailTool);
    }
    expect(trail.traces().single.opacity, 1.0);        //no fade in trail mode

    now = 1350;
    await tester.pump(const Duration(milliseconds: 16));
    expect(visible(), const [Offset(20, 0), Offset(30, 0), Offset(40, 0)]);

    now = 5000;                          //pen held still: the pen position stays
    await tester.pump(const Duration(milliseconds: 16));
    expect(visible(), const [Offset(40, 0)]);

    trail.finish(Colors.red, trailTool);  //after pen-up the rest goes too
    await tester.pump(const Duration(milliseconds: 16));
    expect(trail.traces(), isEmpty);
    trail.dispose();
  });

  test('laser tools keep their own colour and end mode; old settings map to the end modes', () {
    final blue = LaserTool(color: Colors.blue, end: LaserEnd.trail, fadeOutDuration: 2);
    final restored = LaserTool.fromJson(blue.toJson());
    expect(restored.color.toARGB32(), Colors.blue.toARGB32());
    expect(restored.end, LaserEnd.trail);
    expect(restored.fadeOutDuration, 2);

    final old = blue.toJson()..remove('end');
    expect(LaserTool.fromJson({...old, 'fadeOut': false}).end, LaserEnd.instant);
    expect(LaserTool.fromJson({...old, 'fadeOut': true}).end, LaserEnd.fade);
  });

  testWidgets('the trail reaches the pen: close positions move the tip instead of being dropped', (tester) async {
    trail = LaserTrail(onChanged: () => changes++, clock: () => now);
    // width 1: the minimum gap is 0.1
    for (final pos in [const Offset(0, 0), const Offset(5, 0), const Offset(5.03, 0), const Offset(5.06, 0)]) {
      trail.addPoint(Colors.red, PointModel(pos: pos, width: 1), tool);
    }
    // the last two are closer than the gap to (5, 0): only the newest stays, as the tip
    expect(trail.strokes.last.points.map((p) => p.pos), [const Offset(0, 0), const Offset(5, 0), const Offset(5.06, 0)]);
    trail.addPoint(Colors.red, PointModel(pos: const Offset(8, 0), width: 1), tool);
    expect(trail.strokes.last.points.map((p) => p.pos), [const Offset(0, 0), const Offset(5, 0), const Offset(8, 0)]);
    trail.dispose();
  });
}
