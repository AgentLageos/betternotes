import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/models/page/tile.dart';
import 'package:betternotes/features/editor/rendering/page_renderer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drawing order in the Dart renderer when strokes are added between others (undo of an erase).

Stroke line(double y) => Stroke(color: Colors.black, width: 1,
    points: [PointModel(pos: Offset(1, y), width: 1), PointModel(pos: Offset(9, y), width: 1)]);

void main() {
  final strokes = [for (var i = 0; i < 4; i++) line(1.0 + i)];

  test('strokes appended at the end need no positions', () {
    expect(addedStrokePositions(strokes, [strokes[3]]), isNull);
    expect(addedStrokePositions(strokes, [strokes[2], strokes[3]]), isNull);
    expect(addedStrokePositions(strokes, []), isNull);
  });

  test('strokes added between others get their page positions, sorted', () {
    final positions = addedStrokePositions(strokes, [strokes[2], strokes[0]])!;
    expect([for (final p in positions) p.index], [0, 2]);
    expect([for (final p in positions) p.stroke.strokeID], [strokes[0].strokeID, strokes[2].strokeID]);
  });

  test('a tile puts restored strokes back in page order', () {
    final tile = Tile(const Rect.fromLTWH(0, 0, 10, 10));
    tile.addStrokesAsAbstractStrokes([strokes[0], strokes[2]]);
    tile.addStrokesAsAbstractStrokes([strokes[1], strokes[3]]); // appended: 0, 2, 1, 3
    expect(tile.aStrokes.map((a) => a.strokeID).toSet().length, 4);
    tile.sortByPageOrder({for (var i = 0; i < strokes.length; i++) strokes[i].strokeID: i});
    final order = <int>[];
    for (final a in tile.aStrokes) {
      if (order.isEmpty || order.last != a.strokeID) order.add(a.strokeID);
    }
    expect(order, [for (final s in strokes) s.strokeID]);
  });
}
