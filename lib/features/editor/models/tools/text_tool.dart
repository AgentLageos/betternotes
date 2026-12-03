import 'package:frognotes/features/editor/models/tools/tool.dart';

/// Text tool: a tap on the page opens a text box there (or the text box tapped) for typing.
/// The text gets the toolbar's current colour; [fontSize] is in points.
///
/// Works with stylus, finger and mouse alike: only taps act, so one-finger scrolling keeps working
/// ([finger] is not used).
class TextTool extends Tool {
  double fontSize;

  TextTool({double? fontSize, super.finger, super.toolID}) : fontSize = fontSize ?? 12;

  /// Font sizes offered in the tool's menu (points).
  static const List<double> fontSizes = [8, 10, 12, 14, 18, 24, 32, 48];

  TextTool copyWith({double? fontSize, bool? finger, int? toolID}) => TextTool(
        fontSize: fontSize ?? this.fontSize,
        finger: finger ?? this.finger,
        toolID: toolID ?? this.toolID,
      );

  @override
  Map<String, dynamic> toJson() => {
        'type': type,
        'fontSize': fontSize,
        'finger': finger,
      };

  factory TextTool.fromJson(Map<String, dynamic> json) => TextTool(
        fontSize: (json['fontSize'] as num?)?.toDouble(),
        finger: json['finger'] as bool?,
      );

  @override
  String get type => 'TextTool';
}
