import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/tool_options_menus.dart';


import 'package:frognotes/features/editor/components/top_bar/buttons/tool_button.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/width_selector_bar.dart' show toolbarItemSize;



enum ToolType {
  penTool,
  eraserTool,
  selectionTool,
  shapeTool,
  lineTool,
  laserTool,
  textTool,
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
      case ToolType.textTool:
        return Icons.text_fields;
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

class _ToolSelectorBarState extends ConsumerState<ToolSelectorBar> with ToolOptionsMenus {

  @override
  Widget build(BuildContext context) {


    final editorSetup = ref.watch(editorSetupProvider)[editorIndex];
    final tools = editorSetup.tools;
    final selectedIndex = editorSetup.toolIndex;


    return Container(
      height: widget.height,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: tools.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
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
                editTool(toolType, index, buttonKey);
                return;
              }
              ref.read(editorSetupProvider.notifier).setToolIndex(editorIndex, index);
            },
            onLongPress: () => editTool(toolType, index, buttonKey),
            child: Center(
              child: SizedBox.square(
                dimension: toolbarItemSize,
                child: ToolButton(toolIndex: index, selected: isSelected, iconSize: 21),
              ),
            ),
          );
        },
      ),
    );
  }


}
