
import 'package:betternotes/features/editor/models/tools/tool.dart';
import 'package:flutter/material.dart';



enum LineType {
  line,
  arrow,
  sine,
  zigzag,
}
extension LineTypeExtension on LineType {
  String toJson() => name;
  static LineType fromJson(String? value) => LineType.values.firstWhere((e) => e.name == value, orElse: () => LineType.line);
}

/// Solid, dashed or dotted (ET-03); combines with every [LineType].
enum LineStyle {
  solid,
  dashed,
  dotted,
}
extension LineStyleExtension on LineStyle {
  String toJson() => name;
  static LineStyle fromJson(String? value) => LineStyle.values.firstWhere((e) => e.name == value, orElse: () => LineStyle.solid);
}

enum LineOrigin {
  corner,
  center,
}
extension LineOriginExtension on LineOrigin {
  String toJson() => name;
  static LineOrigin fromJson(String value) => LineOrigin.values.firstWhere((e) => e.name == value);
}





class LineTool extends Tool{
  Color iconColor;
  double width;
  LineType line;
  LineOrigin lineOrigin;
  bool snapToGrid;
  /// Grid for [snapToGrid] (mm); 5 fits a checkered A4 page.
  double gridSize;
  LineStyle style;

  /// Last used curve values (ET-03), in mm: wave height and length, dash length and gap, dot
  /// distance. Set by the curve handles, used for the next curve.
  double amplitude;
  double period;
  double dashOn;
  double dashOff;
  double dotSpacing;



  LineTool({
    Color? iconColor,
    double? width,
    super.finger,
    LineType? line,
    LineOrigin? lineOrigin,
    bool? snapToGrid,
    double? gridSize,
    LineStyle? style,
    double? amplitude,
    double? period,
    double? dashOn,
    double? dashOff,
    double? dotSpacing,
    super.toolID,
  })
      : iconColor = iconColor ?? Colors.greenAccent,
        width = width ?? 0.4,
        line = line ?? LineType.line,
        lineOrigin = lineOrigin ?? LineOrigin.corner,
        snapToGrid = snapToGrid ?? false,
        gridSize = gridSize ?? 5,
        style = style ?? LineStyle.solid,
        amplitude = amplitude ?? 3,
        period = period ?? 10,
        dashOn = dashOn ?? 3,
        dashOff = dashOff ?? 2,
        dotSpacing = dotSpacing ?? 2
  ;

  LineTool copyWith({
    Color? iconColor,
    double? width,
    bool? finger,
    LineType? line,
    LineOrigin? lineOrigin,
    bool? snapToGrid,
    double? gridSize,
    LineStyle? style,
    double? amplitude,
    double? period,
    double? dashOn,
    double? dashOff,
    double? dotSpacing,
    int? toolID
  }) {
    return LineTool(
        iconColor: iconColor ?? this.iconColor,
        width: width ?? this.width,
        finger: finger ?? this.finger,
        line: line ?? this.line,
        lineOrigin: lineOrigin ?? this.lineOrigin,
        snapToGrid: snapToGrid ?? this.snapToGrid,
        gridSize: gridSize ?? this.gridSize,
        style: style ?? this.style,
        amplitude: amplitude ?? this.amplitude,
        period: period ?? this.period,
        dashOn: dashOn ?? this.dashOn,
        dashOff: dashOff ?? this.dashOff,
        dotSpacing: dotSpacing ?? this.dotSpacing,
        toolID: toolID ?? this.toolID

    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'iconColor': iconColor.toARGB32(),
    'width': width,
    'finger': finger,
    'line': line.toJson(),
    'lineOrigin': lineOrigin.toJson(),
    'snapToGrid': snapToGrid,
    'gridSize': gridSize,
    'style': style.toJson(),
    'amplitude': amplitude,
    'period': period,
    'dashOn': dashOn,
    'dashOff': dashOff,
    'dotSpacing': dotSpacing,
  };

  factory LineTool.fromJson(Map<String, dynamic> json) => LineTool(
    iconColor: Color(json['iconColor']),
    width: json['width'],
    finger: json['finger'],
    line: LineTypeExtension.fromJson(json['line']),
    lineOrigin: LineOriginExtension.fromJson(json['lineOrigin']),
    snapToGrid: json['snapToGrid'],
    gridSize: (json['gridSize'] as num?)?.toDouble(),
    style: LineStyleExtension.fromJson(json['style']),
    amplitude: (json['amplitude'] as num?)?.toDouble(),
    period: (json['period'] as num?)?.toDouble(),
    dashOn: (json['dashOn'] as num?)?.toDouble(),
    dashOff: (json['dashOff'] as num?)?.toDouble(),
    dotSpacing: (json['dotSpacing'] as num?)?.toDouble(),
  );

  @override
  String get type => 'LineTool';

}