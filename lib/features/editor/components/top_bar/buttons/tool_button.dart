import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/models/tools/text_tool.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/providers/global_providers.dart';
import '../../../models/tools/line_tool.dart';
import '../../../models/tools/shape_tool.dart';
import 'package:frognotes/features/editor/models/tools/tool.dart';


final editorIndex = 0;



class ToolButton extends ConsumerWidget {   //widget for displaying tools

  final int toolIndex;

  /// Shown instead of the toolbar's tool at [toolIndex] (e.g. in the palette of
  /// the toolbar customization page).
  final Tool? tool;

  /// Selected tools are filled with the primary color.
  final bool selected;

  /// Icon size; null uses the surrounding icon theme.
  final double? iconSize;

  const ToolButton({super.key, required this.toolIndex, this.selected = false, this.iconSize}) : tool = null;

  const ToolButton.forTool(Tool this.tool, {super.key, this.selected = false, this.iconSize}) : toolIndex = -1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final button = _build(context, ref);
    if (iconSize == null) return button;
    return IconTheme.merge(data: IconThemeData(size: iconSize), child: button);
  }

  Widget _build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final backgroundColor = selected ? scheme.primary : scheme.primary.withValues(alpha: 0.25);
    final iconColor = selected ? scheme.onPrimary : scheme.onSurface;




    Tool tool = this.tool ?? ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    if(tool is PenTool) {

      late IconData icon;
      if (tool.penType == PenType.fountain) {
        icon = Icons.brush;
      } else if (tool.penType == PenType.pencil) {
        icon = Icons.edit_outlined;
      } else if (tool.penType == PenType.marker) {
        icon = Icons.drive_file_rename_outline_sharp;
      } else {
        icon = Icons.edit;
      }

      if (tool.finger == true) icon = Icons.front_hand;




      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          icon,
          color: iconColor,
        ),
      );
    }


    else if(tool is EraserTool) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          Icons.edit_off,
          color: iconColor,
        ),
      );
    }
    else if(tool is EraserTool) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          Icons.edit_off,
          color: iconColor,
        ),
      );
    }
    else if (tool is SelectionTool) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          Icons.crop_free,
          color: iconColor,
        ),
      );
    }
    else if (tool is ShapeTool) {


      late IconData icon;
      if (tool.shape == ShapeShape.line) {
        icon = Icons.horizontal_rule;
      } else if (tool.shape == ShapeShape.arrow) {
        icon = Icons.arrow_right_alt_rounded;
      } else if (tool.shape == ShapeShape.rect) {
        icon = Icons.crop_3_2;
      } else if (tool.shape == ShapeShape.circle) {
        icon = Icons.circle_outlined;
      } else if (tool.shape == ShapeShape.triangle) {
        icon = Icons.change_history_rounded;
      } else {
        icon = Icons.crop_3_2;
      }

      if (tool.finger == true) icon = Icons.front_hand;


      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          icon,
          color: iconColor,
        ),
      );
    }
    else if (tool is LineTool) {


      late IconData icon;
      if (tool.line == LineType.line) {
        icon = Icons.horizontal_rule;
      } else if (tool.line == LineType.arrow) {
        icon = Icons.arrow_right_alt_rounded;
      } else if (tool.line == LineType.sine) {
        icon = Icons.waves;
      } else if (tool.line == LineType.zigzag) {
        icon = Icons.show_chart;
      } else {
        icon = Icons.horizontal_rule;
      }

      if (tool.finger == true) icon = Icons.front_hand;


      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          icon,
          color: iconColor,
        ),
      );
    }



    else if (tool is TextTool) {
      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: backgroundColor),
        child: Icon(Icons.text_fields, color: iconColor),
      );
    }

    else if (tool is LaserTool){

      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          Icons.light_mode_outlined,
          color: tool.color,          //each laser tool shows its own colour
        ),
      );
    }


    else{

      return Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: backgroundColor,
        ),
        child: Icon(
          Icons.edit,
          color: iconColor,
        ),
      );
    }


  }
}