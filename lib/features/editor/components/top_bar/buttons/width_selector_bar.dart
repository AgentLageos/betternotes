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
  ConsumerState<StrokeWidthSelectorBar> createState() => _StrokeWidthSelectorBarState();


}

class _StrokeWidthSelectorBarState extends ConsumerState<StrokeWidthSelectorBar> {
  final editorIndex = 0;

  Future<void> _pickStrokeWidth(int index) async {
    final setup = ref.read(editorSetupProvider)[editorIndex];
    final picked = await showStrokeWidthDialog(context, setup.widths[index]);
    if (picked != null) {
      ref.read(editorSetupProvider.notifier).setWidth(editorIndex, index, picked);
      if (index == setup.widthIndex) widget.onStrokeWidthSelected(picked);
    }
  }

  /// A tap on the selected width opens its picker, any other tap selects (long press always edits).
  void _onTap(int index, int selectedIndex, List<double> strokeWidths) {
    if (index == selectedIndex) {
      _pickStrokeWidth(index);
      return;
    }
    widget.onStrokeWidthSelected(strokeWidths[index]);
    ref.read(editorSetupProvider.notifier).setWidthIndex(editorIndex, index);
  }

  @override
  Widget build(BuildContext context) {
    final strokeWidths = ref.watch(editorSetupProvider.select((e) => e[editorIndex].widths));
    final selectedIndex = ref.watch(editorSetupProvider.select((e) => e[editorIndex].widthIndex));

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
          return GestureDetector(
            onTap: () => _onTap(index, selectedIndex, strokeWidths),
            onLongPress: () => _pickStrokeWidth(index),
            child: Center(child: StrokeWidthDot(width: strokeWidths[index], selected: isSelected)),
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
  const StrokeWidthDot({super.key, required this.width, this.selected = false, this.size = toolbarItemSize});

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
        decoration: BoxDecoration(color: selected ? scheme.onPrimary : scheme.onSurface, shape: BoxShape.circle),
      ),
    );
  }
}

/// A color dot; selected colors get a ring in the primary color with a small gap,
/// so even black on a dark ring stays recognizable.
class ColorDot extends StatelessWidget {
  const ColorDot({super.key, required this.color, this.selected = false, this.size = toolbarItemSize});

  final Color color;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring = size / 14;     // ~2.3 at the toolbar size; the dot is ~22
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(ring * 1.2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: ring),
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

/// Dialog with a slider for a pen width; returns the new width or null.
Future<double?> showStrokeWidthDialog(BuildContext context, double initial) async {
    final text = AppLocalizations.of(context)!;

    double tempWidth = initial.clamp(0.2, 10.0);


    return showDialog<double>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(text.adjust_stroke_width),
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Slider(
                    value: tempWidth,
                    min: 0.2,
                    max: 10.0,
                    divisions: 49,
                    label: tempWidth.toStringAsFixed(1),
                    onChanged: (v) {
                      setDialogState(() => tempWidth = v);
                    },
                  ),
                  Container(
                    height: 40,
                    width: 100,
                    alignment: Alignment.center,
                    child: CustomPaint(
                      painter: StrokeWidthPreviewPainter(tempWidth),
                    ),
                  ),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(text.cancel),
            ),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context, tempWidth);
              },
              child: Text(text.apply),
            ),
          ],
        );
      },
    );

}

class StrokeWidthPreviewPainter extends CustomPainter {       //for previewing the width in the pop up window
  final double strokeWidth;

  StrokeWidthPreviewPainter(this.strokeWidth);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3+3*strokeWidth;
    canvas.drawLine(
      Offset(size.width / 2, size.height / 2),
      Offset(size.width / 2, size.height / 2),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant StrokeWidthPreviewPainter oldDelegate) =>
      oldDelegate.strokeWidth != strokeWidth;
}
