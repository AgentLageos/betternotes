import 'package:betternotes/features/editor/models/tools/tool.dart';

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


  EraserTool({
    double? width,
    Shape? shape,
    bool? partial,
    super.finger,

    super.toolID,
  })
      : width = width ?? 4.0,
        shape = shape ?? Shape.circle,
        partial = partial ?? false
  ;

  EraserTool copyWith({
    double? width,
    Shape? shape,
    bool? partial,
    bool? finger,
    int? toolID
  }) {
    return EraserTool(
        width: width ?? this.width,
        shape: shape ?? this.shape,
        partial: partial ?? this.partial,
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
  };

  factory EraserTool.fromJson(Map<String, dynamic> json) => EraserTool(
    width: json['width'],
    finger: json['finger'],
    shape: ShapeExtension.fromJson(json['shape']),
    partial: json['partial'] == true,
  );

  @override
  String get type => 'EraserTool';

}