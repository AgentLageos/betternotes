import 'package:flutter/material.dart';

import '../../../../core/utils/id_generator.dart';
import '../../../../l10n/app_localizations.dart';
import 'page_model.dart';

/// Line pattern of a page background.
enum PageLines {
  none,
  ruled,
  squared;

  static PageLines fromName(String? name) =>
      PageLines.values.firstWhere((l) => l.name == name, orElse: () => PageLines.none);
}

/// A common paper size, in mm (portrait).
class PaperSize {
  const PaperSize(this.id, this.width, this.height);

  final String id;
  final double width;
  final double height;

  static const a3 = PaperSize('A3', 297, 420);
  static const a4 = PaperSize('A4', 210, 297);
  static const a5 = PaperSize('A5', 148, 210);
  static const a6 = PaperSize('A6', 105, 148);
  static const letter = PaperSize('Letter', 215.9, 279.4);
  static const legal = PaperSize('Legal', 215.9, 355.6);

  static const all = [a3, a4, a5, a6, letter, legal];

  /// The paper size of [width] x [height] in either orientation, if it is a common one.
  static PaperSize? match(double width, double height) {
    for (final s in all) {
      if (_near(s.width, width) && _near(s.height, height)) return s;
      if (_near(s.width, height) && _near(s.height, width)) return s;
    }
    return null;
  }
}

bool _near(double a, double b) => (a - b).abs() < 0.05;

/// A page setup (size, paper color, line pattern) that can be applied to the default page
/// of new documents or to pages of an open document. Built-in presets are defined in code
/// ([builtInPagePresets]); custom ones are stored in the editor setup.
class PagePreset {
  PagePreset({
    String? id,
    this.name = '',
    required this.width,
    required this.height,
    this.pageColor = Colors.white,
    this.lines = PageLines.none,
    this.spacing = 8,
    this.lineColor = const Color(0xFFBDBDBD),
    this.lineWidth = 0.3,
    this.builtIn = false,
  }) : id = id ?? 'custom_${IdGenerator.next()}';

  final String id;

  /// Name of a custom preset (built-in presets are named by [label]).
  final String name;
  final double width;
  final double height;
  final Color pageColor;
  final PageLines lines;

  /// Line distance in mm (ruled: between lines, squared: square size).
  final double spacing;
  final Color lineColor;
  final double lineWidth;
  final bool builtIn;

  bool get isLandscape => width > height;

  PagePreset copyWith({
    String? id,
    String? name,
    double? width,
    double? height,
    Color? pageColor,
    PageLines? lines,
    double? spacing,
    Color? lineColor,
    double? lineWidth,
    bool? builtIn,
  }) =>
      PagePreset(
        id: id ?? this.id,
        name: name ?? this.name,
        width: width ?? this.width,
        height: height ?? this.height,
        pageColor: pageColor ?? this.pageColor,
        lines: lines ?? this.lines,
        spacing: spacing ?? this.spacing,
        lineColor: lineColor ?? this.lineColor,
        lineWidth: lineWidth ?? this.lineWidth,
        builtIn: builtIn ?? this.builtIn,
      );

  /// A custom copy (new ID) to start a new preset from, e.g. from a built-in one.
  PagePreset duplicate(String newName) => copyWith(id: 'custom_${IdGenerator.next()}', name: newName, builtIn: false);

  List<double> get _horizontalSpaces => lines == PageLines.none ? const [] : [spacing];
  List<double> get _verticalSpaces => lines == PageLines.squared ? [spacing] : const [];

  /// [page] with this preset's size, color and background lines (its content stays).
  PageModel applyTo(PageModel page) => page
      .copyWith(
        pageWidth: width,
        pageHeight: height,
        pageColor: pageColor,
        horizontalSpaces: _horizontalSpaces,
        verticalSpaces: _verticalSpaces,
      )
      .withBackgroundSpacing(_horizontalSpaces, _verticalSpaces, lineColor, lineWidth);

  /// True if [page] looks exactly like this preset (size, color, lines).
  bool matches(PageModel page) {
    if (!_near(page.pageWidth, width) || !_near(page.pageHeight, height)) return false;
    if (page.pageColor.toARGB32() != pageColor.toARGB32()) return false;
    final h = page.horizontalSpaces.isNotEmpty && page.horizontalSpaces.first > 0.1;
    final v = page.verticalSpaces.isNotEmpty && page.verticalSpaces.first > 0.1;
    final pageLines = h && v ? PageLines.squared : (h ? PageLines.ruled : PageLines.none);
    if (v && !h) return false;     // vertical lines only: no preset looks like that
    if (pageLines != lines) return false;
    if (lines == PageLines.none) return page.backgroundStrokes.isEmpty;
    if (!_near(page.horizontalSpaces.first, spacing)) return false;
    if (page.backgroundStrokes.isEmpty) return false;
    final stroke = page.backgroundStrokes.first;
    return stroke.color.toARGB32() == lineColor.toARGB32() && _near(stroke.width, lineWidth);
  }

  String label(AppLocalizations l) => builtIn ? _builtInLabel(l) : name;

  /// e.g. "A4 · ruled 8 mm", "Letter landscape · blank", "200 × 150 mm · squared 5 mm".
  String description(AppLocalizations l) {
    final paper = PaperSize.match(width, height);
    final size = paper == null
        ? '${_mm(width)} × ${_mm(height)} mm'
        : (isLandscape ? '${paper.id} ${l.landscape}' : paper.id);
    final pattern = switch (lines) {
      PageLines.none => l.page_lines_none,
      PageLines.ruled => '${l.page_lines_ruled} ${_mm(spacing)} mm',
      PageLines.squared => '${l.page_lines_squared} ${_mm(spacing)} mm',
    };
    return '$size · $pattern';
  }

  String _builtInLabel(AppLocalizations l) => switch (id) {
        'a4_blank' => l.preset_blank,
        'a4_ruled_8' => l.preset_ruled,
        'a4_ruled_6' => l.preset_ruled_narrow,
        'a4_squared_5' => l.preset_squared,
        'a4_squared_5_cream' => l.preset_squared_cream,
        'a4_blank_cream' => l.preset_blank_cream,
        'a4l_squared_5' => l.preset_squared_landscape,
        'a5_ruled_7' => l.preset_notebook,
        'letter_ruled' => l.preset_letter_ruled,
        _ => id,
      };

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'width': width,
        'height': height,
        'pageColor': pageColor.toARGB32(),
        'lines': lines.name,
        'spacing': spacing,
        'lineColor': lineColor.toARGB32(),
        'lineWidth': lineWidth,
      };

  factory PagePreset.fromJson(Map<String, dynamic> json) => PagePreset(
        id: json['id'] as String?,
        name: json['name'] as String? ?? '',
        width: (json['width'] as num).toDouble(),
        height: (json['height'] as num).toDouble(),
        pageColor: Color(json['pageColor'] as int),
        lines: PageLines.fromName(json['lines'] as String?),
        spacing: (json['spacing'] as num?)?.toDouble() ?? 8,
        lineColor: Color(json['lineColor'] as int? ?? 0xFFBDBDBD),
        lineWidth: (json['lineWidth'] as num?)?.toDouble() ?? 0.3,
      );
}

String _mm(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

const Color _white = Color(0xFFFFFFFF);
const Color _cream = Color(0xFFFDF6E3);
const Color _blueLine = Color(0xFF90CAF9);
const Color _greyLine = Color(0xFFBDBDBD);
const Color _creamLine = Color(0xFFD9CDB0);

/// Presets that are always there (they can be duplicated, not edited or deleted).
final List<PagePreset> builtInPagePresets = [
  PagePreset(id: 'a4_blank', builtIn: true, width: 210, height: 297, pageColor: _white),
  PagePreset(id: 'a4_ruled_8', builtIn: true, width: 210, height: 297, pageColor: _white,
      lines: PageLines.ruled, spacing: 8, lineColor: _blueLine),
  PagePreset(id: 'a4_ruled_6', builtIn: true, width: 210, height: 297, pageColor: _white,
      lines: PageLines.ruled, spacing: 6, lineColor: _greyLine),
  PagePreset(id: 'a4_squared_5', builtIn: true, width: 210, height: 297, pageColor: _white,
      lines: PageLines.squared, spacing: 5, lineColor: _greyLine, lineWidth: 0.25),
  PagePreset(id: 'a4_squared_5_cream', builtIn: true, width: 210, height: 297, pageColor: _cream,
      lines: PageLines.squared, spacing: 5, lineColor: _creamLine, lineWidth: 0.25),
  PagePreset(id: 'a4_blank_cream', builtIn: true, width: 210, height: 297, pageColor: _cream),
  PagePreset(id: 'a4l_squared_5', builtIn: true, width: 297, height: 210, pageColor: _white,
      lines: PageLines.squared, spacing: 5, lineColor: _greyLine, lineWidth: 0.25),
  PagePreset(id: 'a5_ruled_7', builtIn: true, width: 148, height: 210, pageColor: _white,
      lines: PageLines.ruled, spacing: 7, lineColor: _blueLine),
  PagePreset(id: 'letter_ruled', builtIn: true, width: 215.9, height: 279.4, pageColor: _white,
      lines: PageLines.ruled, spacing: 7.1, lineColor: _blueLine),
];
