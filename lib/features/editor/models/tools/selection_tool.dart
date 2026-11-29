import 'package:betternotes/features/editor/models/tools/tool.dart';
import 'package:flutter/material.dart';

enum SelectionShape {
  lasso,
  rect,

}

extension SelectionShapeExtension on SelectionShape {
  String toJson() => name;
  static SelectionShape fromJson(String value) =>
      SelectionShape.values.firstWhere((e) => e.name == value);
}



class SelectionTool extends Tool{


  SelectionShape shape;
  bool selectionRule;     //when =1 selects everything the selection touches, otherwise only selects objects that are fully inside selection area
  /// Colour of the selection area (fill and outline) and of the highlight of selected strokes.
  Color selectionColor;
  /// Colour of the controls: resize and rotate handles, the menu and its buttons (R10-03).
  Color controlColor;


  SelectionTool({
    SelectionShape? shape,
    bool? selectionRule,
    Color? selectionColor,
    Color? controlColor,
    super.finger,
    super.toolID,
  })
      :shape = shape ?? SelectionShape.lasso,
      selectionRule = selectionRule ?? false,
      selectionColor = selectionColor ?? Colors.blue,
      controlColor = controlColor ?? Colors.red
  ;

  SelectionTool copyWith({
    SelectionShape? shape,
    bool? selectionRule,
    Color? selectionColor,
    Color? controlColor,
    bool? finger,
    int? toolID,
  }) {
    return SelectionTool(
        shape: shape ?? this.shape,
        selectionRule: selectionRule ?? this.selectionRule,
        selectionColor: selectionColor ?? this.selectionColor,
        controlColor: controlColor ?? this.controlColor,
        finger: finger ?? this.finger,
        toolID: toolID ?? this.toolID
    );
  }



  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'shape': shape.toJson(),
    'selectionRule': selectionRule,
    'finger' : finger,
    'selectionColor': selectionColor.toARGB32(),
    'controlColor': controlColor.toARGB32(),
  };

  factory SelectionTool.fromJson(Map<String, dynamic> json) => SelectionTool(
    shape: SelectionShapeExtension.fromJson(json['shape']),
    finger: json['finger'],
    selectionRule: json['selctionRule'],
    selectionColor: Color(json['selectionColor']),
    controlColor: json['controlColor'] is int ? Color(json['controlColor']) : null,
  );


  @override
  String get type => 'SelectionTool';



}