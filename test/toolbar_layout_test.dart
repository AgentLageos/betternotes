import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/toolbar_layout.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';

void main() {
  EditorSetup setup({int colorIndex = 0, int widthIndex = 0, int toolIndex = 0}) => EditorSetup(
        selectorPools: [0, 1, 2, 3],
        tools: [PenTool(), EraserTool(), LaserTool()],
        widths: [0.4, 1.2, 4.0],
        colors: [Colors.black, Colors.blue, Colors.red, Colors.green],
        spaces: [0.4, 0.2, 0.3, 0.1],
        colorIndex: colorIndex,
        widthIndex: widthIndex,
        toolIndex: toolIndex,
      );

  group('sections', () {
    test('move a section to the end and to the front', () {
      expect(setup().moveSection(0, 4).selectorPools, [1, 2, 3, 0]);
      expect(setup().moveSection(3, 0).selectorPools, [3, 0, 1, 2]);
      expect(setup().moveSection(1, 3).selectorPools, [0, 2, 1, 3]);
    });

    test('moving onto its own place changes nothing', () {
      expect(setup().moveSection(1, 1).selectorPools, [0, 1, 2, 3]);
      expect(setup().moveSection(1, 2).selectorPools, [0, 1, 2, 3]);
    });

    test('remove and add back keeps the width, last section stays', () {
      final hidden = setup().removeSection(ToolbarSection.colors);
      expect(hidden.selectorPools, [0, 1, 3]);
      expect(hidden.hiddenSections, [ToolbarSection.colors]);
      expect(hidden.colors.length, 4, reason: 'hidden section keeps its colors');

      final back = hidden.addSection(ToolbarSection.colors, 0);
      expect(back.selectorPools, [2, 0, 1, 3]);
      expect(back.spaces[ToolbarSection.colors], 0.3);

      var one = setup();
      for (final t in [0, 1, 2]) {
        one = one.removeSection(t);
      }
      expect(one.selectorPools, [3]);
      expect(one.removeSection(3).selectorPools, [3]);
    });

    test('resize moves width between neighbours with a minimum', () {
      final s = setup().resizeSections(0, 1, 0.1);
      expect(s.spaces[0], closeTo(0.5, 1e-9));
      expect(s.spaces[1], closeTo(0.1, 1e-9));
      expect(s.spaces[0] + s.spaces[1], closeTo(0.6, 1e-9));

      final squeezed = setup().resizeSections(0, 1, 5);
      expect(squeezed.spaces[1], closeTo(minSectionFraction, 1e-9));
      expect(squeezed.sectionFractions.reduce((a, b) => a + b), closeTo(1, 1e-9));
    });
  });

  group('items', () {
    test('move keeps the selection on the selected item', () {
      final s = setup(colorIndex: 1).moveItem(ToolbarItemKind.color, 1, 4); // blue to the end
      expect(s.colors, [Colors.black, Colors.red, Colors.green, Colors.blue]);
      expect(s.colorIndex, 3);

      final t = setup(colorIndex: 2).moveItem(ToolbarItemKind.color, 0, 4); // black past red
      expect(t.colors[t.colorIndex], Colors.red);

      final u = setup(colorIndex: 1).moveItem(ToolbarItemKind.color, 3, 0); // green to the front
      expect(u.colors[u.colorIndex], Colors.blue);
    });

    test('insert shifts the selection and respects the limit', () {
      final s = setup(widthIndex: 1).insertWidth(2.0, 0);
      expect(s.widths, [2.0, 0.4, 1.2, 4.0]);
      expect(s.widths[s.widthIndex], 1.2);

      var full = setup();
      while (full.colors.length < maxToolbarEntries) {
        full = full.insertColor(Colors.pink);
      }
      expect(full.insertColor(Colors.pink).colors.length, maxToolbarEntries);
    });

    test('remove keeps a valid selection and never empties a list', () {
      final s = setup(toolIndex: 2).removeItem(ToolbarItemKind.tool, 2);
      expect(s.tools.length, 2);
      expect(s.toolIndex, 1);

      final t = setup(colorIndex: 2).removeItem(ToolbarItemKind.color, 0);
      expect(t.colors[t.colorIndex], Colors.red);

      var one = setup();
      while (one.widths.length > 1) {
        one = one.removeItem(ToolbarItemKind.width, 0);
      }
      expect(one.removeItem(ToolbarItemKind.width, 0).widths, [4.0]);
      expect(one.widthIndex, 0);
    });

    test('operations never mutate the old setup', () {
      final s = setup();
      final colors = s.colors;
      s.insertColor(Colors.pink).moveItem(ToolbarItemKind.color, 0, 3).replaceColor(0, Colors.white);
      s.removeItem(ToolbarItemKind.color, 1);
      expect(identical(s.colors, colors), isTrue);
      expect(s.colors, [Colors.black, Colors.blue, Colors.red, Colors.green]);
    });

    test('suggestions: unused color, thicker width', () {
      expect(setup().suggestedNewColor.toARGB32(), isNot(anyOf(
        Colors.black.toARGB32(), Colors.blue.toARGB32(), Colors.red.toARGB32(), Colors.green.toARGB32())));
      expect(setup().suggestedNewWidth, 6.0);
      expect(setup().insertWidth(9.0).suggestedNewWidth, 10.0);
    });

    test('reset restores the defaults and keeps the page', () {
      final s = setup(colorIndex: 3).removeSection(ToolbarSection.undoRedo).resetToolbar();
      expect(s.selectorPools, ToolbarSection.all);
      expect(s.colors.length, ToolbarDefaults.colors.length);
      expect(s.colorIndex, 0);
      expect(s.tools.length, ToolbarDefaults.tools.length);
    });
  });
}
