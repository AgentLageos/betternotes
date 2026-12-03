import 'package:frognotes/features/editor/models/tools/tool.dart';

enum Shape {
  circle,
  rect,
}


extension ShapeExtension on Shape {
  String toJson() => name;
  static Shape fromJson(String value) =>
      Shape.values.firstWhere((e) => e.name == value);
}



class EraserTool extends Tool{

  double width;

  Shape shape;

  /// Cuts strokes where it passes instead of removing whole strokes (R10-02). Images are removed
  /// as with the whole-stroke eraser (when the eraser touches an image's edge).
  bool partial;

  /// After erasing (pen-up), the tool selected before the eraser is selected again.
  bool returnToPrevious;


  EraserTool({
    double? width,
    Shape? shape,
    bool? partial,
    bool? returnToPrevious,
    super.finger,

    super.toolID,
  })
      : width = width ?? 4.0,
        shape = shape ?? Shape.circle,
        partial = partial ?? false,
        returnToPrevious = returnToPrevious ?? true
  ;

  EraserTool copyWith({
    double? width,
    Shape? shape,
    bool? partial,
    bool? returnToPrevious,
    bool? finger,
    int? toolID
  }) {
    return EraserTool(
        width: width ?? this.width,
        shape: shape ?? this.shape,
        partial: partial ?? this.partial,
        returnToPrevious: returnToPrevious ?? this.returnToPrevious,
        finger: finger ?? this.finger,
        toolID: toolID ?? this.toolID
    );
  }






  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'width': width,
    'finger': finger,
    'shape': shape.toJson(),
    'partial': partial,
    'returnToPrevious': returnToPrevious,
  };

  factory EraserTool.fromJson(Map<String, dynamic> json) => EraserTool(
    width: json['width'],
    finger: json['finger'],
    shape: ShapeExtension.fromJson(json['shape']),
    partial: json['partial'] == true,
    returnToPrevious: json['returnToPrevious'] as bool?,
  );

  @override
  String get type => 'EraserTool';

}