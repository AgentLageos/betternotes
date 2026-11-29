import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';


import 'package:betternotes/features/editor/components/top_bar/buttons/tool_button.dart';
import 'package:betternotes/features/editor/models/tools/eraser_tool.dart';
import 'package:betternotes/features/editor/models/tools/laser_tool.dart';
import 'package:betternotes/features/editor/models/tools/pen_tool.dart';
import 'package:betternotes/features/editor/models/tools/selection_tool.dart';
import '../../../models/tools/line_tool.dart';
import 'package:betternotes/features/editor/models/tools/shape_tool.dart';
import 'package:betternotes/features/editor/models/tools/tool.dart';
import '../../../../../l10n/app_localizations.dart';
import 'package:betternotes/core/providers/global_providers.dart';
import 'package:betternotes/core/components/color_picker.dart';



enum ToolType {
  penTool,
  eraserTool,
  selectionTool,
  shapeTool,
  lineTool,
  laserTool,
  ;

  IconData get icon {
    switch (this) {
      case ToolType.penTool:
        return Icons.edit;
      case ToolType.eraserTool:
        return Icons.edit_off;
      case ToolType.selectionTool:
        return Icons.crop_free;
      case ToolType.shapeTool:
        return Icons.crop_3_2;
      case ToolType.lineTool:
        return Icons.horizontal_rule;
      case ToolType.laserTool:
        return Icons.light_mode_outlined;
    }
  }
}




class ToolSelectorBar extends ConsumerStatefulWidget {
  final double height;
  final Color backgroundColor;

  const ToolSelectorBar({
    super.key,
    required this.height,
    required this.backgroundColor,
  });

  @override
  ConsumerState<ToolSelectorBar> createState() => _ToolSelectorBarState();
}

class _ToolSelectorBarState extends ConsumerState<ToolSelectorBar> {

  final editorIndex = 0;

  int selectedIndex = 0;
  double eraserWidth = 10;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        selectedIndex =ref.read(editorSetupProvider.select((editors) => editors[editorIndex].toolIndex));
      });
    });
  }






  @override
  Widget build(BuildContext context) {


    final editorSetup = ref.watch(editorSetupProvider)[editorIndex];
    final tools = editorSetup.tools;


    return Container(
      height: widget.height,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: tools.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final toolType = tools[index];
          final isSelected = index == selectedIndex;

          final GlobalKey buttonKey = GlobalKey();

          return GestureDetector(
            key: buttonKey,
            onTap: () {
              // A tap on the selected tool opens its settings, any other tap selects it
              // (long press always opens the settings).
              if (isSelected) {
                _editTool(toolType, index, buttonKey);
                return;
              }
              setState(() {
                selectedIndex = index;
                ref.read(editorSetupProvider.notifier).setToolIndex(editorIndex, index);
              });
            },
            onLongPress: () => _editTool(toolType, index, buttonKey),
            child: Container(
              width: 50,
              height: 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Theme.of(context).colorScheme.onSurface: Colors.transparent,
                  width: 3,
                ),
              ),
              child: ToolButton(toolIndex: index),
            ),
          );
        },
      ),
    );
  }


  void _editTool(Tool toolType, int toolIndex, buttonKey) {
    print(toolType);
    switch (toolType) {
      case PenTool():
        _showPenSetupDialog(toolIndex, buttonKey);
      case EraserTool():
        _showEraserWidthDialog(toolIndex, buttonKey);
      case SelectionTool():
        _showSelectionSetupDialog(toolIndex, buttonKey);
      case ShapeTool():
        _showShapeSetupDialog(toolIndex, buttonKey);
      case LineTool():
        _showLineSetupDialog(toolIndex, buttonKey);
      case LaserTool():
        _showLaserSetupDialog(toolIndex, buttonKey);
    }


  }








  void _showEraserWidthDialog(int toolIndex, GlobalKey buttonKey) {

    final language = AppLocalizations.of(context)!;
    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    if (tool is EraserTool) {
      final currentWidth = tool.width;

      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      double tempWidth = currentWidth;
      bool finger = tool.finger;
      bool partial = tool.partial;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(language.adjust_eraser_width),
                    Slider(
                      min: 1,
                      max: 50,
                      divisions: 49,
                      value: tempWidth,
                      label: "${tempWidth.round()}",
                      onChanged: (value) {
                        setState(() {
                          tempWidth = value;
                        });
                      },
                    ),
                    SizedBox(height: 4),
                    Text("${language.current} ${tempWidth.toStringAsFixed(1)}"),

                    const Divider(),

                    Text(language.eraser_mode, style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 4),
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: false, label: Text(language.eraser_whole_stroke)),
                        ButtonSegment(value: true, label: Text(language.eraser_partial)),
                      ],
                      selected: {partial},
                      onSelectionChanged: (v) => setState(() => partial = v.first),
                    ),

                    const Divider(),

                    Text(
                      language.input,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    SwitchListTile(
                      dense: true,
                      title: Text(language.erase_with_finger),
                      value: finger,
                      onChanged: (v) {
                        setState(() {
                          finger = v;
                        });
                      },
                    ),



                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {
                            // copyWith keeps the tool's ID and shape (each eraser tool has its own settings)
                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, tool.copyWith(width: tempWidth, finger: finger, partial: partial));

                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }
    else {
      return;
    }
  }


  void _showSelectionSetupDialog( int toolIndex, GlobalKey buttonKey) {

    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    final language = AppLocalizations.of(context)!;

    if (tool is SelectionTool) {

      SelectionShape shape = tool.shape;
      bool selectionRule = ref.watch(editorSetupProvider)[editorIndex].selectionMode;
      bool finger = tool.finger;
      Color areaColor = tool.selectionColor;
      Color controlColor = tool.controlColor;

      Widget colorRow(String title, Color color, void Function(Color) onPicked, BuildContext menuContext) => ListTile(
            dense: true,
            title: Text(title),
            trailing: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(menuContext).colorScheme.onSurface),
              ),
            ),
            onTap: () async {
              final picked = await pickColor(menuContext, color);
              if (picked != null) onPicked(picked);
            },
          );

      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    Text(
                      language.selection_shape,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    const SizedBox(height: 8),

                    RadioListTile<SelectionShape>(dense: true, value: SelectionShape.lasso, groupValue: shape, title: Text(language.lasso), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<SelectionShape>(dense: true, value: SelectionShape.rect, groupValue: shape, title: Text(language.rectangle), onChanged: (v) {setState(() {shape = v!;});},),
                    //RadioListTile<SelectionShape>(dense: true, value: SelectionShape.lasso, groupValue: shape, title: Text(language.lasso), onChanged: (v) {setState(() {shape = v!;});},),

                    const Divider(),

                    Text(
                      language.selection_rule,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    SwitchListTile(
                      dense: true,
                      title: Text(language.select_on_touch),
                      subtitle: Text(language.will_select_touching),
                      value: selectionRule,
                      onChanged: (v) {
                        setState(() {
                          selectionRule = v;
                        });
                      },
                    ),

                    const Divider(),

                    colorRow(language.selection_area_color, areaColor, (c) => setState(() => areaColor = c), context),
                    colorRow(language.selection_control_color, controlColor, (c) => setState(() => controlColor = c), context),

                    const Divider(),

                    Text(
                      language.input,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    SwitchListTile(
                      dense: true,
                      title: Text(language.select_with_finger),
                      value: finger,
                      onChanged: (v) {
                        setState(() {
                          finger = v;
                        });
                      },
                    ),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {

                            // copyWith keeps the tool's ID (each selection tool has its own settings)
                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, tool.copyWith(shape: shape, selectionRule: selectionRule, finger: finger, selectionColor: areaColor, controlColor: controlColor));
                            ref.read(editorSetupProvider.notifier).setSelectionMode(editorIndex, selectionRule);

                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }
    else {
      return;
    }
  }


  void _showPenSetupDialog(int toolIndex, GlobalKey buttonKey) {

    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    final language = AppLocalizations.of(context)!;


    if (tool is PenTool) {

      PenType penType = tool.penType;
      AutoLine autoline = tool.autoLine;
      bool straightLineXYAlign = tool.straightLineXYAlign;
      bool finger = tool.finger;




      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    Text(
                      language.pen_type,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    const SizedBox(height: 8),

                    RadioListTile<PenType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: PenType.normal, groupValue: penType, title: Text(language.normal), onChanged: (v) {setState(() {penType = v!;});},),
                    RadioListTile<PenType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: PenType.fountain, groupValue: penType, title: Text(language.fountain_pen), onChanged: (v) {setState(() {penType = v!;});},),

                    RadioListTile<PenType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: PenType.marker, groupValue: penType, title: Text(language.marker), onChanged: (v) {setState(() {penType = v!;});},),

                    //TODO   VVV   REIMLEMENT ME   VVV
                    /*
                    RadioListTile<PenType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: PenType.pencil, groupValue: penType, title: Text("${language.pencil} [NOT IMPLEMENTED]"), onChanged: (v) {setState(() {penType = v!;});},),
                    const Divider(),
                    Text(language.draw_straight_lines, style: TextStyle(fontWeight: FontWeight.bold),),
                    RadioListTile<AutoLine>(dense: true, visualDensity: VisualDensity(vertical: -4), value: AutoLine.disabled, groupValue: autoline, title: Text(language.disabled), onChanged: (v) {setState(() {autoline = v!;});},),
                    RadioListTile<AutoLine>(dense: true, visualDensity: VisualDensity(vertical: -4), value: AutoLine.detectStraight, groupValue: autoline, title: Text(language.auto_detect), onChanged: (v) {setState(() {autoline = v!;});},),
                    RadioListTile<AutoLine>(dense: true, visualDensity: VisualDensity(vertical: -4), value: AutoLine.hold, groupValue: autoline, title: Text(language.hold_for_line), onChanged: (v) {setState(() {autoline = v!;});},),
                    SwitchListTile(dense: true, title: Text(language.align_xy), subtitle: Text(language.lines_will_tend_to), value: straightLineXYAlign, onChanged: (v) {setState(() {straightLineXYAlign = v;});},),

                     */

                    const Divider(),

                    Text(language.input, style: TextStyle(fontWeight: FontWeight.bold),),

                    SwitchListTile(dense: true, title: Text(language.draw_with_finger), value: finger, onChanged: (v) {setState(() {finger = v;});},),

                    const SizedBox(height: 8),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {

                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, PenTool(penType: penType, autoLine: autoline, straightLineXYAlign: straightLineXYAlign, finger: finger, ));


                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );

    } else {
      return;
    }
  }


  void _showShapeSetupDialog(int toolIndex, GlobalKey buttonKey) {

    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    final language = AppLocalizations.of(context)!;


    if (tool is ShapeTool) {

      ShapeShape shape = tool.shape;
      ShapeOrigin shapeOrigin = tool.shapeOrigin;
      bool snapToGrid = tool.snapToGrid;
      double gridSize = tool.gridSize;
      bool finger = tool.finger;




      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    Text(
                      language.shape,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    const SizedBox(height: 8),

                    //RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.line, groupValue: shape, title: Text(language.line), onChanged: (v) {setState(() {shape = v!;});},),
                    //RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.arrow, groupValue: shape, title: Text(language.arrow), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.rect, groupValue: shape, title: Text(language.rect), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.circle, groupValue: shape, title: Text(language.circle), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.triangle, groupValue: shape, title: Text(language.triangle), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.pentagon, groupValue: shape, title: Text(language.pentagon), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.hexagon, groupValue: shape, title: Text(language.hexagon), onChanged: (v) {setState(() {shape = v!;});},),
                    RadioListTile<ShapeShape>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeShape.octagon, groupValue: shape, title: Text(language.octagon), onChanged: (v) {setState(() {shape = v!;});},),

                    const Divider(),

                    Text(language.shape_origin, style: TextStyle(fontWeight: FontWeight.bold),),

                    RadioListTile<ShapeOrigin>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeOrigin.corner, groupValue: shapeOrigin, title: Text(language.corner), onChanged: (v) {setState(() {shapeOrigin = v!;});},),
                    RadioListTile<ShapeOrigin>(dense: true, visualDensity: VisualDensity(vertical: -4), value: ShapeOrigin.center, groupValue: shapeOrigin, title: Text(language.center), onChanged: (v) {setState(() {shapeOrigin = v!;});},),

                    SwitchListTile(dense: true, title: Text(language.snap_to_grid), value: snapToGrid, onChanged: (v) {setState(() {snapToGrid = v;});},),
                    if (snapToGrid) Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text('${language.grid_size}: ${gridSize.toStringAsFixed(1)} mm'),
                    ),
                    if (snapToGrid) Slider(value: gridSize, min: 1, max: 20, divisions: 38, onChanged: (v) {setState(() {gridSize = v;});},),

                    const Divider(),

                    Text(language.input, style: TextStyle(fontWeight: FontWeight.bold),),

                    SwitchListTile(dense: true, title: Text(language.draw_with_finger), value: finger, onChanged: (v) {setState(() {finger = v;});},),

                    const SizedBox(height: 8),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {

                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, tool.copyWith(shape: shape, shapeOrigin: shapeOrigin, snapToGrid: snapToGrid, gridSize: gridSize, finger: finger));


                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );

    } else {
      return;
    }
  }

  void _showLineSetupDialog(int toolIndex, GlobalKey buttonKey) {

    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    final language = AppLocalizations.of(context)!;


    if (tool is LineTool) {

      LineType line = tool.line;
      LineStyle style = tool.style;
      double gridSize = tool.gridSize;
      LineOrigin lineOrigin = tool.lineOrigin;
      bool snapToGrid = tool.snapToGrid;
      bool finger = tool.finger;




      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false,
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [

                    Text(
                      language.shape,
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),

                    const SizedBox(height: 8),


                    RadioListTile<LineType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineType.line, groupValue: line, title: Text(language.line), onChanged: (v) {setState(() {line = v!;});},),
                    RadioListTile<LineType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineType.arrow, groupValue: line, title: Text(language.arrow), onChanged: (v) {setState(() {line = v!;});},),
                    RadioListTile<LineType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineType.sine, groupValue: line, title: Text(language.sine), onChanged: (v) {setState(() {line = v!;});},),
                    RadioListTile<LineType>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineType.zigzag, groupValue: line, title: Text(language.zigzag), onChanged: (v) {setState(() {line = v!;});},),

                    const Divider(),

                    Text(language.line_style, style: TextStyle(fontWeight: FontWeight.bold),),

                    RadioListTile<LineStyle>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineStyle.solid, groupValue: style, title: Text(language.solid), onChanged: (v) {setState(() {style = v!;});},),
                    RadioListTile<LineStyle>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineStyle.dashed, groupValue: style, title: Text(language.dashed), onChanged: (v) {setState(() {style = v!;});},),
                    RadioListTile<LineStyle>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineStyle.dotted, groupValue: style, title: Text(language.dotted), onChanged: (v) {setState(() {style = v!;});},),


                    const Divider(),

                    Text(language.shape_origin, style: TextStyle(fontWeight: FontWeight.bold),),

                    RadioListTile<LineOrigin>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineOrigin.corner, groupValue: lineOrigin, title: Text(language.corner), onChanged: (v) {setState(() {lineOrigin = v!;});},),
                    RadioListTile<LineOrigin>(dense: true, visualDensity: VisualDensity(vertical: -4), value: LineOrigin.center, groupValue: lineOrigin, title: Text(language.center), onChanged: (v) {setState(() {lineOrigin = v!;});},),



                    SwitchListTile(dense: true, title: Text(language.snap_to_grid), value: snapToGrid, onChanged: (v) {setState(() {snapToGrid = v;});},),
                    if (snapToGrid) Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text('${language.grid_size}: ${gridSize.toStringAsFixed(1)} mm'),
                    ),
                    if (snapToGrid) Slider(value: gridSize, min: 1, max: 20, divisions: 38, onChanged: (v) {setState(() {gridSize = v;});},),

                    const Divider(),

                    Text(language.input, style: TextStyle(fontWeight: FontWeight.bold),),

                    SwitchListTile(dense: true, title: Text(language.draw_with_finger), value: finger, onChanged: (v) {setState(() {finger = v;});},),

                    const SizedBox(height: 8),

                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {

                            // copyWith keeps the remembered curve values (amplitude, period, spacing)
                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, tool.copyWith(line: line, style: style, lineOrigin: lineOrigin, snapToGrid: snapToGrid, gridSize: gridSize, finger: finger));


                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );

    } else {
      return;
    }
  }

  void _showLaserSetupDialog(int toolIndex, GlobalKey buttonKey) {

    final language = AppLocalizations.of(context)!;
    final tool = ref.watch(editorSetupProvider)[editorIndex].tools[toolIndex];

    if (tool is LaserTool) {
      final currentWidth = tool.width;

      final RenderBox buttonRenderBox =
      buttonKey.currentContext!.findRenderObject() as RenderBox;
      final Offset buttonPosition = buttonRenderBox.localToGlobal(Offset.zero);
      final Size buttonSize = buttonRenderBox.size;

      double tempWidth = currentWidth;
      bool finger = tool.finger;

      bool leavaTrail = tool.leaveTrail;
      LaserEnd end = tool.end;
      Color color = tool.color;

      double fadeOutDuration = tool.fadeOutDuration;
      if (fadeOutDuration > 20) fadeOutDuration = 20;

      showMenu(
        context: context,
        position: RelativeRect.fromLTRB(
          buttonPosition.dx,
          buttonPosition.dy + buttonSize.height,
          buttonPosition.dx + buttonSize.width,
          buttonPosition.dy,
        ),
        items: [
          PopupMenuItem(
            enabled: false, // prevents it from being selected directly
            child: StatefulBuilder(
              builder: (context, setState) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      dense: true,
                      title: Text(language.laser_color),
                      trailing: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(color: Theme.of(context).colorScheme.onSurface),
                        ),
                      ),
                      onTap: () async {
                        final picked = await pickColor(context, color);
                        if (picked != null) setState(() => color = picked);
                      },
                    ),

                    const Divider(),

                    Text(language.laser_width),
                    Slider(
                      min: 0.1,
                      max: 10,
                      divisions: 99,
                      value: tempWidth,
                      label: "${tempWidth.round()}",
                      onChanged: (value) {
                        setState(() {
                          tempWidth = value;
                        });
                      },
                    ),
                    SizedBox(height: 4),
                    Text("${language.current} ${tempWidth.toStringAsFixed(1)}"),

                    const Divider(),

                    Text(language.laser_end, style: TextStyle(fontWeight: FontWeight.bold),),
                    SizedBox(height: 4),
                    SegmentedButton<LaserEnd>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: LaserEnd.fade, label: Text(language.laser_end_fade)),
                        ButtonSegment(value: LaserEnd.trail, label: Text(language.laser_end_trail)),
                        ButtonSegment(value: LaserEnd.instant, label: Text(language.laser_end_instant)),
                      ],
                      selected: {end},
                      onSelectionChanged: (v) => setState(() => end = v.first),
                    ),
                    SizedBox(height: 8),

                    if (end != LaserEnd.instant) Text(end == LaserEnd.trail ? language.laser_trail_duration : language.fade_out_duration),
                    if (end != LaserEnd.instant)
                    Slider(
                      min: 0.1,
                      max: 20,
                      divisions: 99,
                      value: fadeOutDuration,
                      label: "${fadeOutDuration.round()}",
                      onChanged: (value) {
                        setState(() {
                          fadeOutDuration = value;
                        });
                      },
                    ),
                    SizedBox(height: 4),
                    if (end != LaserEnd.instant) Text("${language.current} ${fadeOutDuration.toStringAsFixed(1)}s"),

                    SwitchListTile(dense: true, title: Text(language.leave_trail), value: leavaTrail, onChanged: (v) {setState(() {leavaTrail = v;});},),

                    const Divider(),

                    Text(language.input, style: TextStyle(fontWeight: FontWeight.bold),),

                    SwitchListTile(dense: true, title: Text(language.draw_with_finger), value: finger, onChanged: (v) {setState(() {finger = v;});},),



                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).pop(),
                          child: Text(language.cancel),
                        ),
                        TextButton(
                          onPressed: () {
                            // copyWith keeps the tool's ID and icon colour (each laser tool has its own settings)
                            ref.read(editorSetupProvider.notifier).setTool(editorIndex, toolIndex, tool.copyWith(width: tempWidth, finger: finger, leaveTrail: leavaTrail, end: end, fadeOutDuration: fadeOutDuration, color: color));
                            Navigator.of(context).pop();
                          },
                          child: Text(language.ok),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }
    else {
      return;
    }
  }








}


