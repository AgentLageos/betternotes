import 'package:betternotes/features/editor/models/tools/tool.dart';
import 'package:flutter/material.dart';

/// How a laser stroke disappears after pen-up.
enum LaserEnd {
  /// Stays briefly, then fades out as a whole; the white core turns into the colour first.
  fade,

  /// Vanishes from its first point onwards: each point disappears [LaserTool.fadeOutDuration]
  /// seconds after it was drawn, already while drawing (a trail following the pen).
  trail,

  /// Disappears at pen-up.
  instant;

  static LaserEnd fromJson(Object? value) =>
      LaserEnd.values.where((e) => e.name == value).firstOrNull ?? LaserEnd.fade;
}

class LaserTool extends Tool{
  Color color;
  Color iconColor;
  double width;
  bool leaveTrail; //when enabled, the laser pointer leaves a trail; otherwise it is a single dot
  LaserEnd end;
  /// Seconds: the whole fade ([LaserEnd.fade]) or how long each point stays ([LaserEnd.trail]).
  double fadeOutDuration;

  LaserTool({
    Color? color,
    Color? iconColor,
    double? width,
    super.finger,
    bool? leaveTrail,
    LaserEnd? end,
    double? fadeOutDuration,
    super.toolID,
  })
      : color = color ?? Colors.red,
        iconColor = iconColor ?? Colors.black,
        width = width ?? 0.4,
        leaveTrail = leaveTrail ?? true,
        end = end ?? LaserEnd.fade,
        fadeOutDuration = fadeOutDuration ?? 4
  ;

  LaserTool copyWith({
    Color? color,
    Color? iconColor,
    double? width,
    bool? finger,
    bool? leaveTrail,
    LaserEnd? end,
    double? fadeOutDuration,
    int? toolID
  }) {
    return LaserTool(
        color: color ?? this.color,
        iconColor: iconColor ?? this.iconColor,
        width: width ?? this.width,
        finger: finger ?? this.finger,
        leaveTrail: leaveTrail ?? this.leaveTrail,
        end: end ?? this.end,
        fadeOutDuration: fadeOutDuration ?? this.fadeOutDuration,
        toolID: toolID ?? this.toolID

    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'type': type,
    'color': color.toARGB32(),
    'iconColor': iconColor.toARGB32(),
    'width': width,
    'finger': finger,
    'leaveTrail': leaveTrail,
    'end': end.name,
    'fadeOutDuration': fadeOutDuration,
  };

  factory LaserTool.fromJson(Map<String, dynamic> json) => LaserTool(
    color: Color(json['color']),
    iconColor: Color(json['iconColor']),
    width: json['width'],
    finger: json['finger'],
    leaveTrail: json['leaveTrail'],
    // settings from before the end modes had a fadeOut switch (off = disappear at pen-up)
    end: json.containsKey('end') ? LaserEnd.fromJson(json['end'])
        : json['fadeOut'] == false ? LaserEnd.instant : LaserEnd.fade,
    fadeOutDuration:  json['fadeOutDuration'],
  );

  @override
  String get type => 'LaserTool';

}
