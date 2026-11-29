import 'dart:math';
import 'dart:ui';

import 'package:betternotes/features/editor/editing/line_curve.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/models/tools/line_tool.dart';
import 'package:flutter_test/flutter_test.dart';

/// ET-03: the curves of the line tool (points, handles, dragging).

LineCurve curve(LineType type, {LineStyle style = LineStyle.solid, Offset end = const Offset(40, 0)}) => LineCurve(
      type: type,
      style: style,
      start: Offset.zero,
      end: end,
      amplitude: 3,
      period: 10,
      dashOn: 3,
      dashOff: 2,
      dotSpacing: 2,
      color: const Color(0xFF000000),
      width: 0.4,
    );

void main() {
  test('sine runs from start to end with the amplitude as its height', () {
    final pts = curve(LineType.sine).points();
    expect(pts.first, Offset.zero);
    expect((pts.last - const Offset(40, 0)).distance, lessThan(1e-9));
    final top = pts.map((p) => p.dy).reduce(max);
    expect(top, closeTo(3, 1e-3));
    // first crest a quarter wave in
    final crest = pts.firstWhere((p) => p.dy > 3 - 1e-3);
    expect(crest.dx, closeTo(2.5, 0.5));
  });

  test('a sine along another direction is rotated with the line', () {
    final pts = curve(LineType.sine, end: const Offset(0, 40)).points();
    // the wave goes across the line: along x, with the normal of (0, 1) = (-1, 0)
    expect(pts.map((p) => p.dx.abs()).reduce(max), closeTo(3, 1e-3));
    expect(pts.last.dy, closeTo(40, 1e-9));
  });

  test('zigzag corners alternate at quarter and three quarter waves', () {
    final pts = curve(LineType.zigzag).points();
    expect(pts.first, Offset.zero);
    expect(pts[1], const Offset(2.5, 3));
    expect(pts[2], const Offset(7.5, -3));
    expect(pts[3], const Offset(12.5, 3));
    expect(pts.last.dx, closeTo(40, 1e-9));
    expect(pts.last.dy, closeTo(0, 1e-9)); // 40 mm = 4 whole waves
  });

  test('dashes: dashed and dotted patterns, arrow heads solid', () {
    expect(curve(LineType.line).toStroke().dash, isNull);
    final dashed = curve(LineType.line, style: LineStyle.dashed).toStroke();
    expect(dashed.dash!.on, 3);
    expect(dashed.dash!.off, 2);
    expect(dashed.kind, StrokeKind.shape);
    final dotted = curve(LineType.sine, style: LineStyle.dotted).toStroke();
    expect(dotted.dash!.on, 0);
    expect(dotted.dash!.off, 2);
    final arrow = curve(LineType.arrow, style: LineStyle.dashed).toStroke();
    expect(arrow.points.length, 5);
    expect(arrow.dash!.solidFrom, 2);
  });

  test('handles and what a touch hits', () {
    final c = curve(LineType.sine, style: LineStyle.dashed);
    final h = c.handles();
    expect(h[CurveHandle.amplitude], const Offset(2.5, 3));
    expect(h[CurveHandle.period], const Offset(10, 0));
    expect(h[CurveHandle.spacing]!.dy, closeTo(-7, 1e-9)); // beside the wave
    expect(c.hit(const Offset(39, 0.5), 3), CurveHandle.end);
    expect(c.hit(const Offset(2.4, 3.3), 1), CurveHandle.amplitude);
    expect(c.hit(const Offset(20, 0.2), 1), CurveHandle.body); // on the wave, away from handles
    expect(c.hit(const Offset(20, 20), 3), isNull);
    // a plain line has only end points
    expect(curve(LineType.line).handles().keys, [CurveHandle.start, CurveHandle.end]);
  });

  test('dragging handles', () {
    final c = curve(LineType.sine, style: LineStyle.dashed);
    expect(c.drag(CurveHandle.amplitude, const Offset(0, 2)).amplitude, closeTo(5, 1e-9));
    expect(c.drag(CurveHandle.amplitude, const Offset(0, -8)).amplitude, closeTo(-5, 1e-9)); // flips
    expect(c.drag(CurveHandle.period, const Offset(5, 3)).period, closeTo(15, 1e-9));
    expect(c.drag(CurveHandle.period, const Offset(-20, 0)).period, 2); // minimum
    final moved = c.drag(CurveHandle.body, const Offset(1, 2));
    expect([moved.start, moved.end], [const Offset(1, 2), const Offset(41, 2)]);
    expect(c.drag(CurveHandle.end, const Offset(0, 10)).end, const Offset(40, 10));
    // spacing keeps the dash/gap ratio
    final spaced = c.drag(CurveHandle.spacing, const Offset(5, 0));
    expect(spaced.dashOn + spaced.dashOff, closeTo(10, 1e-9));
    expect(spaced.dashOn / spaced.dashOff, closeTo(1.5, 1e-9));
    final dots = curve(LineType.line, style: LineStyle.dotted).drag(CurveHandle.spacing, const Offset(-10, 0));
    expect(dots.dotSpacing, greaterThanOrEqualTo(0.4 * 1.5));
  });

  test('the tool remembers the values', () {
    final tool = LineTool(line: LineType.sine);
    final c = LineCurve.start(tool, Offset.zero, const Color(0xFF000000), 0.4).copyWith(amplitude: 7, period: 12);
    final remembered = c.rememberIn(tool);
    expect([remembered.amplitude, remembered.period, remembered.toolID], [7, 12, tool.toolID]);
    final json = LineTool.fromJson(remembered.toJson());
    expect([json.amplitude, json.period, json.line, json.style], [7, 12, LineType.sine, LineStyle.solid]);
    expect(LineCurve.editable(LineTool(line: LineType.line)), isFalse);
    expect(LineCurve.editable(LineTool(line: LineType.arrow, style: LineStyle.dotted)), isTrue);
  });

  test('with a grid the ends snap and moving goes in grid steps; the wave handles stay free', () {
    final c = curve(LineType.sine).copyWith(start: const Offset(10, 10), end: const Offset(50, 10));
    expect(c.drag(CurveHandle.end, const Offset(3.4, 1.2), grid: 5).end, const Offset(55, 10));
    expect(c.drag(CurveHandle.end, const Offset(1.2, 1.2), grid: 5).end, const Offset(50, 10)); // small move: stays
    expect(c.drag(CurveHandle.start, const Offset(-2.6, 0), grid: 2).start, const Offset(8, 10));
    final moved = c.drag(CurveHandle.body, const Offset(7, 2), grid: 5);
    expect([moved.start, moved.end], [const Offset(15, 10), const Offset(55, 10)]);
    expect(c.drag(CurveHandle.amplitude, const Offset(0, 1.3), grid: 5).amplitude, closeTo(4.3, 1e-9));
    expect(LineTool.fromJson(LineTool(gridSize: 4).toJson()).gridSize, 4);
    expect(LineTool().gridSize, 5);
  });
}
