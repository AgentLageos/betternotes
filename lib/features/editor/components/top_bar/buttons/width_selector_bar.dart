import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../../core/providers/global_providers.dart';
import 'package:frognotes/l10n/app_localizations.dart';

class StrokeWidthSelectorBar extends ConsumerStatefulWidget {
  final double height;
  final void Function(double) onStrokeWidthSelected;

  const StrokeWidthSelectorBar({
    super.key,
    required this.height,
    required this.onStrokeWidthSelected,
  });

  @override
  ConsumerState<StrokeWidthSelectorBar> createState() =>
      _StrokeWidthSelectorBarState();
}

class _StrokeWidthSelectorBarState
    extends ConsumerState<StrokeWidthSelectorBar> {
  final editorIndex = 0;

  void _pickStrokeWidth(BuildContext item, int index) {
    final setup = ref.read(editorSetupProvider)[editorIndex];
    showStrokeWidthMenu(item, setup.widths[index], (width) {
      ref
          .read(editorSetupProvider.notifier)
          .setWidth(editorIndex, index, width);
      if (index == ref.read(editorSetupProvider)[editorIndex].widthIndex)
        widget.onStrokeWidthSelected(width);
    });
  }

  /// A tap on the selected width opens its picker, any other tap selects (long press always edits).
  void _onTap(
    BuildContext item,
    int index,
    int selectedIndex,
    List<double> strokeWidths,
  ) {
    if (index == selectedIndex) {
      _pickStrokeWidth(item, index);
      return;
    }
    widget.onStrokeWidthSelected(strokeWidths[index]);
    ref.read(editorSetupProvider.notifier).setWidthIndex(editorIndex, index);
  }

  @override
  Widget build(BuildContext context) {
    final strokeWidths = ref.watch(
      editorSetupProvider.select((e) => e[editorIndex].widths),
    );
    final selectedIndex = ref.watch(
      editorSetupProvider.select((e) => e[editorIndex].widthIndex),
    );

    return Container(
      height: widget.height,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: strokeWidths.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final isSelected = index == selectedIndex;
          return Builder(
            builder: (item) => GestureDetector(
              onTap: () => _onTap(item, index, selectedIndex, strokeWidths),
              onLongPress: () => _pickStrokeWidth(item, index),
              child: Center(
                child: StrokeWidthDot(
                  width: strokeWidths[index],
                  selected: isSelected,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Size of the width, color and tool items in the editor toolbar. The bar is
/// 40 high, so this leaves a margin of 4 above and below.
const double toolbarItemSize = 32;

/// A width shown as a dot of matching size; selected widths sit on a circle in
/// the primary color.
class StrokeWidthDot extends StatelessWidget {
  const StrokeWidthDot({
    super.key,
    required this.width,
    this.selected = false,
    this.size = toolbarItemSize,
  });

  final double width;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dot = (3 + 1.6 * width).clamp(3.0, size * 0.75);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? scheme.primary : Colors.transparent,
      ),
      child: Container(
        width: dot,
        height: dot,
        decoration: BoxDecoration(
          color: selected ? scheme.onPrimary : scheme.onSurface,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// A color dot; selected colors get a ring in the primary color with a small gap,
/// so even black on a dark ring stays recognizable.
class ColorDot extends StatelessWidget {
  const ColorDot({
    super.key,
    required this.color,
    this.selected = false,
    this.size = toolbarItemSize,
  });

  final Color color;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring = size / 14; // ~2.3 at the toolbar size; the dot is ~22
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring * 1.2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? scheme.primary : Colors.transparent,
          width: ring,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: scheme.onSurface.withValues(alpha: 0.25)),
        ),
      ),
    );
  }
}

/// The widths (mm) the width menu steps through: fine steps where a small difference shows,
/// coarser ones for wide pens.
const List<double> strokeWidthSteps = [
  0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, //
  1.2, 1.4, 1.6, 1.8, 2.0, 2.5, 3.0, 3.5, 4.0, 5.0, 6.0, 7.0, 8.0, 10.0,
];

/// Index of the step closest to [width].
int nearestStrokeWidthStep(double width) {
  var best = 0;
  for (var i = 1; i < strokeWidthSteps.length; i++) {
    if ((strokeWidthSteps[i] - width).abs() <
        (strokeWidthSteps[best] - width).abs())
      best = i;
  }
  return best;
}

/// A width as text: "0.3 mm", "1 mm", "0.15 mm".
String formatStrokeWidth(double width) {
  var t = width.toStringAsFixed(2);
  if (t.contains('.')) t = t.replaceFirst(RegExp(r'\.?0+$'), '');
  return '$t mm';
}

/// The options menu of a width, below [anchor] (the width's item), like the tools' menus: every
/// change applies right away through [onChanged] (the slider when released).
void showStrokeWidthMenu(
  BuildContext anchor,
  double initial,
  ValueChanged<double> onChanged,
) {
  final text = AppLocalizations.of(anchor)!;
  final box = anchor.findRenderObject() as RenderBox;
  final position = box.localToGlobal(Offset.zero);
  var width = initial;
  var step = nearestStrokeWidthStep(initial);

  showMenu(
    context: anchor,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy + box.size.height,
      position.dx + box.size.width,
      position.dy,
    ),
    items: [
      PopupMenuItem(
        enabled: false,
        child: StatefulBuilder(
          builder: (context, setState) {
            final scheme = Theme.of(context).colorScheme;
            void select(int index, {bool apply = true}) {
              setState(() {
                step = index.clamp(0, strokeWidthSteps.length - 1);
                width = strokeWidthSteps[step];
              });
              if (apply) onChanged(width);
            }

            // the menu item is disabled (not selectable), which dims icons; its buttons aren't disabled
            return IconTheme.merge(
              data: const IconThemeData(opacity: 1),
              child: SizedBox(
                width: 280,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text.stroke_width,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.remove),
                          onPressed: width <= strokeWidthSteps.first
                              ? null
                              // from a width between two steps, "−" goes to the step below it
                              : () => select(
                                  strokeWidthSteps[step] < width
                                      ? step
                                      : step - 1,
                                ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              SizedBox(
                                height: 36,
                                child: Center(
                                  child: Container(
                                    width: (3 + 3 * width).clamp(3.0, 36.0),
                                    height: (3 + 3 * width).clamp(3.0, 36.0),
                                    decoration: BoxDecoration(
                                      color: scheme.onSurface,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                formatStrokeWidth(width),
                                style: TextStyle(color: scheme.onSurface),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add),
                          onPressed: width >= strokeWidthSteps.last
                              ? null
                              : () => select(
                                  strokeWidthSteps[step] > width
                                      ? step
                                      : step + 1,
                                ),
                        ),
                      ],
                    ),
                    Slider(
                      value: step.toDouble(),
                      min: 0,
                      max: (strokeWidthSteps.length - 1).toDouble(),
                      divisions: strokeWidthSteps.length - 1,
                      label: formatStrokeWidth(strokeWidthSteps[step]),
                      onChanged: (v) => select(v.round(), apply: false),
                      onChangeEnd: (v) => select(v.round()),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}
