
import 'package:betternotes/features/editor/models/tools/tool.dart';
import 'package:flutter/material.dart';



enum ShapeShape {
  line,
  arrow,
  rect,
  circle,
  triangle,
  pentagon,
  hexagon,
  octagon,
}
extension ShapeExtension on ShapeShape {
  String toJson() => name;
  static ShapeShape fromJson(String value) => ShapeShape.values.firstWhere((e) => e.name == value);
}

enum ShapeOrigin {
  corner,
  center,
}
extension ShapeOriginExtension on ShapeOrigin {
  String toJson() => name;
  static ShapeOrigin fromJson(String value) => ShapeOrigin.values.firstWhere((e) => e.name == value);
}





class ShapeTool extends Tool{
  Color iconColor;
  double width;
  ShapeShape shape;
  ShapeOrigin shapeOrigin;
  bool snapToGrid;
  /// Grid for [snapToGrid] (mm); 5 fits a checkered A4 page.
  double gridSize;



  ShapeTool({
    Color? iconColor,
    double? width,
    super.finger,
    ShapeShape? shape,
    ShapeOrigin? shapeOrigin,
    bool? snapToGrid,
    double? gridSize,
    super.toolID,
  })
      : iconColor = iconColor ?? Colors.greenAccent,
        width = width ?? 0.4,
        shape = shape ?? ShapeShape.rect,
        shapeOrigin = shapeOrigin ?? ShapeOrigin.corner,
        snapToGrid = snapToGrid ?? false,
        gridSize = gridSize ?? 5
  ;

  ShapeTool copyWith({
    Color? iconColor,
    double? width,
    bool? finger,
    ShapeShape? shape,
    ShapeOrigin? shapeOrigin,
    bool? snapToGrid,
    double? gridSize,
    int? toolID
  }) {
    return ShapeTool(
        iconColor: iconColor ?? this.iconColor,
        width: width ?? this.width,
        finger: finger ?? this.finger,
        shape: shape ?? this.shape,
        shapeOrigin: shapeOrigin ?? this.shapeOrigin,
        snapToGrid: snapToGrid ?? this.snapToGrid,
        gridSize: gridSize ?? this.gridSize,
        toolID: toolID ?? this.toolID

    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'iconColor': iconColor.toARGB32(),
    'width': width,
    'finger': finger,
    'shape': shape.toJson(),
    'shapeOrigin': shapeOrigin.toJson(),
    'snapToGrid': snapToGrid,
    'gridSize': gridSize,
  };

  factory ShapeTool.fromJson(Map<String, dynamic> json) => ShapeTool(
    iconColor: Color(json['iconColor']),
    width: json['width'],
    finger: json['finger'],
    shape: ShapeExtension.fromJson(json['shape']),
    shapeOrigin: ShapeOriginExtension.fromJson(json['shapeOrigin']),
    snapToGrid: json['snapToGrid'],
    gridSize: (json['gridSize'] as num?)?.toDouble(),
  );

  @override
  String get type => 'ShapeTool';

}