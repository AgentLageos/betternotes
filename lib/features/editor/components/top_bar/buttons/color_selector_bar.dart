import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/components/top_bar/buttons/width_selector_bar.dart' show ColorDot;


import '../../../../../core/components/color_picker.dart';
import 'package:frognotes/core/utils/color_channels.dart';

class ColorSelectorBar extends ConsumerStatefulWidget {
  final double height;
  final Color backgroundColor;
  final void Function(Color) onColorSelected;

  const ColorSelectorBar({
    super.key,
    required this.height,
    required this.backgroundColor,
    required this.onColorSelected,
  });

  @override
  ConsumerState<ColorSelectorBar> createState() => _ColorSelectorBarState();
}

class _ColorSelectorBarState extends ConsumerState<ColorSelectorBar> {
  final int editorIndex = 0;

  /// A tap on the selected colour opens its picker, any other tap selects (long press always edits).
  void _onTap(int index, int selectedIndex, List<Color> colors) {
    if (index == selectedIndex) {
      _editColor(index, selectedIndex, colors);
      return;
    }
    widget.onColorSelected(colors[index]);
    ref.read(editorSetupProvider.notifier).setColorIndex(editorIndex, index);
  }

  Future<void> _editColor(int index, int selectedIndex, List<Color> colors) async {
    final picked = await pickColor(context, colors[index]);
    if (picked != null) {
      ref.read(editorSetupProvider.notifier).setColor(editorIndex, index, picked);
      if (index == selectedIndex) widget.onColorSelected(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(editorSetupProvider.select((e) => e[editorIndex].colors));
    final selectedIndex = ref.watch(editorSetupProvider.select((e) => e[editorIndex].colorIndex));
    return Container(
      height: widget.height,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: colors.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final color = colors[index];
          final isSelected = index == selectedIndex;

          return GestureDetector(
            onTap: () => _onTap(index, selectedIndex, colors),
            onLongPress: () => _editColor(index, selectedIndex, colors),
            child: Center(child: ColorDot(color: color, selected: isSelected)),
          );
        },
      ),
    );
  }
}



class ColorPicker extends StatefulWidget {
  final Color initialColor;
  final ValueChanged<Color> onColorChanged;

  const ColorPicker({
    super.key,
    required this.initialColor,
    required this.onColorChanged,
  });

  @override
  State<ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<ColorPicker> {
  double red = 0, green = 0, blue = 0;

  @override
  void initState() {
    super.initState();
    red = widget.initialColor.red8.toDouble();
    green = widget.initialColor.green8.toDouble();
    blue = widget.initialColor.blue8.toDouble();
  }

  void _updateColor() {
    final color = Color.fromARGB(255, red.toInt(), green.toInt(), blue.toInt());
    widget.onColorChanged(color);

  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Slider(
          value: red,
          max: 255,
          activeColor: Colors.red,
          label: "Red",
          onChanged: (v) {
            setState(() => red = v);
            _updateColor();
          },
        ),
        Slider(
          value: green,
          max: 255,
          activeColor: Colors.green,
          label: "Green",
          onChanged: (v) {
            setState(() => green = v);
            _updateColor();
          },
        ),
        Slider(
          value: blue,
          max: 255,
          activeColor: Colors.blue,
          label: "Blue",
          onChanged: (v) {
            setState(() => blue = v);
            _updateColor();
          },
        ),
        Container(
          width: 60,
          height: 60,
          margin: const EdgeInsets.only(top: 10),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.fromARGB(255, red.toInt(), green.toInt(), blue.toInt()),
            border: Border.all(color: Colors.black),
          ),
        )
      ],
    );
  }
}