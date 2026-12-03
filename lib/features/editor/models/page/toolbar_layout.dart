import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../tools/eraser_tool.dart';
import '../tools/laser_tool.dart';
import '../tools/text_tool.dart';
import '../tools/line_tool.dart';
import '../tools/pen_tool.dart';
import '../tools/selection_tool.dart';
import '../tools/shape_tool.dart';
import '../tools/tool.dart';
import 'editor_setup.dart';

/// Section types of the editor toolbar, as stored in [EditorSetup.selectorPools].
/// [EditorSetup.spaces] is indexed by these types (not by position), so a section
/// keeps its width when it is moved, hidden or shown again.
abstract final class ToolbarSection {
  static const int tools = 0;
  static const int widths = 1;
  static const int colors = 2;
  static const int undoRedo = 3;

  static const List<int> all = [tools, widths, colors, undoRedo];
}

/// The item lists of the toolbar that can be edited.
enum ToolbarItemKind { tool, width, color }

/// Upper limit for the number of pen widths and of colors (and tools) in the toolbar.
const int maxToolbarEntries = 50;

/// Smallest share of the toolbar width a visible section can be resized to.
const double minSectionFraction = 0.06;

/// Factory defaults of the toolbar, used for new installs and "Reset".
abstract final class ToolbarDefaults {
  static List<int> get selectorPools => [...ToolbarSection.all];
  static List<Tool> get tools => [PenTool(), EraserTool(), SelectionTool(), LineTool(), ShapeTool(), TextTool(), LaserTool()];
  static List<double> get widths => [0.4, 1.2, 4.0];
  static List<Color> get colors => [Colors.black, Colors.blue, Colors.red, Colors.green, Colors.yellow];
  static List<double> get spaces => [0.325, 0.25, 0.3, 0.125];
}

/// Colors offered (in this order) when a color is added to the toolbar.
const List<Color> suggestedColors = [
  Color(0xFF000000), Color(0xFF2196F3), Color(0xFFF44336), Color(0xFF4CAF50),
  Color(0xFFFFEB3B), Color(0xFF9C27B0), Color(0xFFFF9800), Color(0xFF009688),
  Color(0xFF795548), Color(0xFFE91E63), Color(0xFF3F51B5), Color(0xFF8BC34A),
  Color(0xFF00BCD4), Color(0xFF9E9E9E), Color(0xFFFFFFFF),
];

/// Toolbar layout operations. All of them return a new [EditorSetup] and never
/// mutate the lists of the old one (Riverpod only notices replaced state).
extension ToolbarLayout on EditorSetup {
  bool hasSection(int type) => selectorPools.contains(type);

  List<int> get hiddenSections => [for (final t in ToolbarSection.all) if (!selectorPools.contains(t)) t];

  int itemCount(ToolbarItemKind kind) => switch (kind) {
        ToolbarItemKind.tool => tools.length,
        ToolbarItemKind.width => widths.length,
        ToolbarItemKind.color => colors.length,
      };

  // ---- sections ----

  /// Moves the section at position [from] so that it ends up before the section
  /// that is at position [to] now ([to] == length: to the end).
  EditorSetup moveSection(int from, int to) {
    if (from < 0 || from >= selectorPools.length) return this;
    to = to.clamp(0, selectorPools.length);
    final pools = [...selectorPools];
    final type = pools.removeAt(from);
    if (to > from) to--;
    pools.insert(to, type);
    return copyWith(selectorPools: pools);
  }

  /// Hides a section. The last visible section can't be removed.
  EditorSetup removeSection(int type) {
    if (!selectorPools.contains(type) || selectorPools.length <= 1) return this;
    return copyWith(selectorPools: [...selectorPools]..remove(type));
  }

  /// Shows a hidden section at position [at] (default: at the end).
  EditorSetup addSection(int type, [int? at]) {
    if (selectorPools.contains(type) || !ToolbarSection.all.contains(type)) return this;
    final pools = [...selectorPools];
    pools.insert((at ?? pools.length).clamp(0, pools.length), type);
    var newSpaces = _fullSpaces();
    if (newSpaces[type] <= 0) newSpaces[type] = ToolbarDefaults.spaces[type];
    return copyWith(selectorPools: pools, spaces: newSpaces);
  }

  /// Moves the border between two neighbouring visible sections by [delta]
  /// (a share of the whole toolbar width; positive = to the right). Neither
  /// section gets smaller than [minSectionFraction].
  EditorSetup resizeSections(int leftType, int rightType, double delta) {
    if (!selectorPools.contains(leftType) || !selectorPools.contains(rightType)) return this;
    final s = _fullSpaces();
    final total = selectorPools.fold<double>(0, (sum, t) => sum + s[t]);
    if (total <= 0) return this;
    final pair = s[leftType] + s[rightType];
    final min = minSectionFraction * total;
    if (pair < 2 * min) return this;
    final left = (s[leftType] + delta * total).clamp(min, pair - min);
    s[leftType] = left;
    s[rightType] = pair - left;
    return copyWith(spaces: s);
  }

  /// Share of the toolbar width of each visible section, in [selectorPools] order.
  List<double> get sectionFractions {
    final s = _fullSpaces();
    final total = selectorPools.fold<double>(0, (sum, t) => sum + s[t]);
    if (total <= 0) return [for (final _ in selectorPools) 1 / selectorPools.length];
    return [for (final t in selectorPools) s[t] / total];
  }

  List<double> _fullSpaces() {
    final s = [...spaces];
    while (s.length < ToolbarSection.all.length) {
      s.add(ToolbarDefaults.spaces[s.length]);
    }
    return s;
  }

  // ---- items ----

  /// Moves an item so that it ends up before the item that is at position [to]
  /// now ([to] == length: to the end). The selection follows the selected item.
  EditorSetup moveItem(ToolbarItemKind kind, int from, int to) {
    final n = itemCount(kind);
    if (from < 0 || from >= n) return this;
    to = to.clamp(0, n);
    var target = to > from ? to - 1 : to;
    if (target == from) return this;

    List<T> moved<T>(List<T> list) {
      final l = [...list];
      l.insert(target, l.removeAt(from));
      return l;
    }

    int follow(int selected) {
      if (selected == from) return target;
      if (from < selected && target >= selected) return selected - 1;
      if (from > selected && target <= selected) return selected + 1;
      return selected;
    }

    return switch (kind) {
      ToolbarItemKind.tool => copyWith(tools: moved(tools), toolIndex: follow(toolIndex)),
      ToolbarItemKind.width => copyWith(widths: moved(widths), widthIndex: follow(widthIndex)),
      ToolbarItemKind.color => copyWith(colors: moved(colors), colorIndex: follow(colorIndex)),
    };
  }

  /// Inserts a tool at [at] (default: at the end).
  EditorSetup insertTool(Tool tool, [int? at]) {
    if (tools.length >= maxToolbarEntries) return this;
    final i = (at ?? tools.length).clamp(0, tools.length);
    return copyWith(tools: [...tools]..insert(i, tool), toolIndex: i <= toolIndex ? toolIndex + 1 : toolIndex);
  }

  /// Inserts a pen width at [at] (default: at the end).
  EditorSetup insertWidth(double width, [int? at]) {
    if (widths.length >= maxToolbarEntries) return this;
    final i = (at ?? widths.length).clamp(0, widths.length);
    return copyWith(widths: [...widths]..insert(i, width), widthIndex: i <= widthIndex ? widthIndex + 1 : widthIndex);
  }

  /// Inserts a color at [at] (default: at the end).
  EditorSetup insertColor(Color color, [int? at]) {
    if (colors.length >= maxToolbarEntries) return this;
    final i = (at ?? colors.length).clamp(0, colors.length);
    return copyWith(colors: [...colors]..insert(i, color), colorIndex: i <= colorIndex ? colorIndex + 1 : colorIndex);
  }

  /// Removes an item. The last tool, width or color can't be removed (the
  /// editor always needs a current one).
  EditorSetup removeItem(ToolbarItemKind kind, int index) {
    final n = itemCount(kind);
    if (n <= 1 || index < 0 || index >= n) return this;

    int follow(int selected) {
      if (index < selected) return selected - 1;
      if (index == selected) return math.min(selected, n - 2);
      return selected;
    }

    return switch (kind) {
      ToolbarItemKind.tool => copyWith(tools: [...tools]..removeAt(index), toolIndex: follow(toolIndex)),
      ToolbarItemKind.width => copyWith(widths: [...widths]..removeAt(index), widthIndex: follow(widthIndex)),
      ToolbarItemKind.color => copyWith(colors: [...colors]..removeAt(index), colorIndex: follow(colorIndex)),
    };
  }

  EditorSetup replaceTool(int index, Tool tool) {
    if (index < 0 || index >= tools.length) return this;
    return copyWith(tools: [...tools]..[index] = tool);
  }

  EditorSetup replaceWidth(int index, double width) {
    if (index < 0 || index >= widths.length) return this;
    return copyWith(widths: [...widths]..[index] = width);
  }

  EditorSetup replaceColor(int index, Color color) {
    if (index < 0 || index >= colors.length) return this;
    return copyWith(colors: [...colors]..[index] = color);
  }

  /// The first color of [suggestedColors] that isn't in the toolbar yet.
  Color get suggestedNewColor {
    final used = colors.map((c) => c.toARGB32()).toSet();
    return suggestedColors.firstWhere((c) => !used.contains(c.toARGB32()), orElse: () => Colors.black);
  }

  /// A width a bit thicker than the thickest one (the width slider goes to 10).
  double get suggestedNewWidth {
    final thickest = widths.isEmpty ? 0.4 : widths.reduce(math.max);
    return (thickest * 1.5).clamp(0.4, 10.0);
  }

  /// Toolbar back to the factory defaults; page and selection settings stay.
  EditorSetup resetToolbar() => copyWith(
        selectorPools: ToolbarDefaults.selectorPools,
        tools: ToolbarDefaults.tools,
        widths: ToolbarDefaults.widths,
        colors: ToolbarDefaults.colors,
        spaces: ToolbarDefaults.spaces,
        toolIndex: 0,
        widthIndex: 0,
        colorIndex: 0,
      );
}
