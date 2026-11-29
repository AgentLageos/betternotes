import 'package:flutter/material.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:betternotes/core/providers/global_providers.dart';


import '../../../../../core/components/color_picker.dart';
import 'package:betternotes/core/utils/color_channels.dart';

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
  List<Color> colors = [
    Colors.black,
  ];

  final int editorIndex = 0;

  int selectedIndex = 0;

  @override
  void initState() {
    super.initState();


    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        selectedIndex =ref.read(editorSetupProvider.select((editors) => editors[editorIndex].colorIndex));
        colors = ref.read(editorSetupProvider.select((editors) => editors[editorIndex].colors));

      });
    });
  }

  /// A tap on the selected colour opens its picker, any other tap selects (long press always edits).
  void _onTap(int index) {
    if (index == selectedIndex) {
      _editColor(index);
      return;
    }
    setState(() {
      selectedIndex = index;
    });
    widget.onColorSelected(colors[index]);

    ref.read(editorSetupProvider.notifier).setColorIndex(editorIndex, index);
  }

  Future<void> _editColor(int index) async {
    final picked = await pickColor(context, colors[index]);
    if (picked != null) {
      setState(() {
        colors[index] = picked;
      });
      if (index == selectedIndex) {
        widget.onColorSelected(picked);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: widget.height,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: colors.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final color = colors[index];
          final isSelected = index == selectedIndex;

          return GestureDetector(
            onTap: () => _onTap(index),
            onLongPress: () => _editColor(index),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(
                  color: isSelected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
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