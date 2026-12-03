
import 'package:frognotes/features/editor/models/tools/tool.dart';
import 'package:flutter/material.dart';


enum AutoLine {
  disabled,
  hold,
  detectStraight,
}
extension AutoLineExtension on AutoLine {
  String toJson() => name;
  static AutoLine fromJson(String value) => AutoLine.values.firstWhere((e) => e.name == value);
}

enum PenType {
  normal,
  fountain,
  pencil,
  marker,
}
extension PenTypeExtension on PenType {
  String toJson() => name;
  static PenType fromJson(String value) => PenType.values.firstWhere((e) => e.name == value);
}





class PenTool extends Tool{
  Color color;
  double width;

  PenType penType;

  AutoLine autoLine; //if and how the pen is able to create straight lines: "DISABLED" : no straight lines, "hold": straight line will be created when puttingpen down and holding still, "detectStraight": draws line when handdrawn line is straight enough
  bool straightLineXYAlign; //when enabled, straight that are almost parallel to x or y axis will be aligned, only works when autoLine is enabled

  /// Holding the pen still at the end of a stroke turns a drawn line, rectangle, triangle,
  /// circle or ellipse into a clean one (see `recognizeShape`).
  bool shapeRecognition;

  /// Scribbling back and forth over strokes erases them instead of drawing (see `scratchedStrokes`).
  bool scratchToErase;


  PenTool({
    Color? color,
    double? width,
    super.finger,
    //bool? pencil,
    //bool? marker,
    PenType? penType,
    AutoLine? autoLine,
    bool? straightLineXYAlign,
    bool? shapeRecognition,
    bool? scratchToErase,
    super.toolID,
  })
      : color = color ?? Colors.black,
        width = width ?? 0.4,
        penType = penType ?? PenType.normal,
        autoLine = autoLine ?? AutoLine.disabled,
        straightLineXYAlign = straightLineXYAlign ?? true,
        shapeRecognition = shapeRecognition ?? false,
        scratchToErase = scratchToErase ?? false
  ;

  PenTool copyWith({
    Color? color,
    double? width,
    bool? finger,
    //bool? pencil,
    //bool? marker,
    PenType? penType,
    AutoLine? autoLine,
    bool? straightLineXYAlign,
    bool? shapeRecognition,
    bool? scratchToErase,
    int? toolID
  }) {
    return PenTool(
        color: color ?? this.color,
        width: width ?? this.width,
        finger: finger ?? this.finger,
        penType: penType ?? this.penType,
        autoLine: autoLine ?? this.autoLine,
        straightLineXYAlign: straightLineXYAlign ?? this.straightLineXYAlign,
        shapeRecognition: shapeRecognition ?? this.shapeRecognition,
        scratchToErase: scratchToErase ?? this.scratchToErase,
        toolID: toolID ?? this.toolID

    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'color': color.toARGB32(),
    'width': width,
    'finger': finger,
    //'pencil': pencil,
    //'marker': marker,
    'penType': penType.toJson(),
    'autoLine': autoLine.toJson(),
    'straightLineXYAlign': straightLineXYAlign,
    'shapeRecognition': shapeRecognition,
    'scratchToErase': scratchToErase,
  };

  factory PenTool.fromJson(Map<String, dynamic> json) => PenTool(
    color: Color(json['color']),
    width: json['width'],
    finger: json['finger'],
    penType: PenTypeExtension.fromJson(json['penType']),
    autoLine: AutoLineExtension.fromJson(json['autoLine']),
    straightLineXYAlign: json['straightLineXYAlign'],
    shapeRecognition: json['shapeRecognition'] as bool?,
    scratchToErase: json['scratchToErase'] as bool?,
  );

  @override
  String get type => 'PenTool';

}