import 'package:betternotes/features/editor/editing/lasso.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Lasso hit test (R10-03).
void main() {
  Stroke stroke(List<Offset> points, {double width = 1}) =>
      Stroke(color: Colors.black, width: -1, points: [for (final p in points) PointModel(pos: p, width: width)]);
  // a square lasso from (10, 10) to (50, 50)
  final square = Lasso(const [Offset(10, 10), Offset(50, 10), Offset(50, 50), Offset(10, 50)]);

  test('a stroke inside is inside and touches', () {
    final s = stroke(const [Offset(20, 20), Offset(30, 30), Offset(40, 25)]);
    expect(square.inside(s), isTrue);
    expect(square.touches(s), isTrue);
  });

  test('a stroke outside neither touches nor is inside', () {
    final s = stroke(const [Offset(60, 20), Offset(70, 30)]);
    expect(square.touches(s), isFalse);
    expect(square.inside(s), isFalse);
  });

  test('a long straight edge crossing the lasso touches it, without a point inside', () {
    final rectEdge = stroke(const [Offset(0, 30), Offset(100, 30)]);
    expect(square.touches(rectEdge), isTrue);
    expect(square.inside(rectEdge), isFalse);
  });

  test('the line width counts for touching', () {
    // centre line 0.8 mm outside the lasso: touches with width 2, not with width 1
    expect(square.touches(stroke(const [Offset(50.8, 20), Offset(50.8, 40)], width: 2)), isTrue);
    expect(square.touches(stroke(const [Offset(50.8, 20), Offset(50.8, 40)], width: 1)), isFalse);
  });

  test('a stroke whose points are inside but whose segment leaves a concave lasso is not inside', () {
    // U-shaped lasso: the gap between the arms is outside
    final u = Lasso(const [Offset(0, 0), Offset(10, 0), Offset(10, 40), Offset(20, 40), Offset(20, 0),
      Offset(30, 0), Offset(30, 50), Offset(0, 50)]);
    final across = stroke(const [Offset(5, 20), Offset(25, 20)]);
    expect(u.contains(const Offset(5, 20)) && u.contains(const Offset(25, 20)), isTrue);
    expect(u.inside(across), isFalse);
    expect(u.touches(across), isTrue);
  });
}
