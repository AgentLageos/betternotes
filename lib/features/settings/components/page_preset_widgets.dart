import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/l10n/app_localizations.dart';

/// A page drawn in its real proportions with its paper color and lines.
///
/// With [trueScale] false (small tiles) the lines are spread to at least 4 px apart, so
/// the pattern stays visible; the exact spacing is in the description text.
class PagePresetThumbnail extends StatelessWidget {
  const PagePresetThumbnail({super.key, required this.preset, this.trueScale = false});

  final PagePreset preset;
  final bool trueScale;

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.25);
    return CustomPaint(painter: _PagePainter(preset, outline, trueScale), child: const SizedBox.expand());
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.preset, this.outline, this.trueScale);

  final PagePreset preset;
  final Color outline;
  final bool trueScale;

  @override
  void paint(Canvas canvas, Size size) {
    if (preset.width <= 0 || preset.height <= 0) return;
    final scale = math.min(size.width / preset.width, size.height / preset.height);
    final w = preset.width * scale;
    final h = preset.height * scale;
    final page = Rect.fromLTWH((size.width - w) / 2, (size.height - h) / 2, w, h);

    canvas.drawRect(page.shift(const Offset(0, 1.5)), Paint()..color = Colors.black.withValues(alpha: 0.12));
    canvas.drawRect(page, Paint()..color = preset.pageColor);

    if (preset.lines != PageLines.none && preset.spacing > 0.1) {
      var step = preset.spacing * scale;
      if (!trueScale) step = math.max(step, 4);
      final paint = Paint()
        ..color = preset.lineColor
        ..strokeWidth = trueScale ? math.max(preset.lineWidth * scale, 0.6) : 0.8;
      canvas.save();
      canvas.clipRect(page);
      for (var y = page.top + step; y < page.bottom; y += step) {
        canvas.drawLine(Offset(page.left, y), Offset(page.right, y), paint);
      }
      if (preset.lines == PageLines.squared) {
        for (var x = page.left + step; x < page.right; x += step) {
          canvas.drawLine(Offset(x, page.top), Offset(x, page.bottom), paint);
        }
      }
      canvas.restore();
    }

    canvas.drawRect(page, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = outline);
  }

  @override
  bool shouldRepaint(covariant _PagePainter old) =>
      old.preset != preset || old.outline != outline || old.trueScale != trueScale;
}

/// A preset as a selectable tile: thumbnail, name and a short description.
class PagePresetTile extends StatelessWidget {
  const PagePresetTile({
    super.key,
    required this.preset,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.width = 132,
  });

  final PagePreset preset;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Material(
        color: selected ? scheme.primary.withValues(alpha: 0.12) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.onSurface.withValues(alpha: 0.15),
            width: selected ? 2.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 110,
                  child: Stack(
                    children: [
                      Positioned.fill(child: PagePresetThumbnail(preset: preset)),
                      if (selected)
                        Positioned(
                          right: 0,
                          top: 0,
                          child: Icon(Icons.check_circle, color: scheme.primary, size: 22),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  preset.label(l),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: selected ? FontWeight.bold : FontWeight.w600),
                ),
                Text(
                  preset.description(l),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: scheme.onSurface.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Built-in presets followed by the custom ones, as a wrapping grid of tiles.
class PagePresetGrid extends StatelessWidget {
  const PagePresetGrid({
    super.key,
    required this.presets,
    this.isSelected,
    required this.onTap,
    this.onLongPress,
    this.tileWidth = 132,
  });

  final List<PagePreset> presets;
  final bool Function(PagePreset preset)? isSelected;
  final void Function(PagePreset preset) onTap;
  final void Function(PagePreset preset)? onLongPress;
  final double tileWidth;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final preset in presets)
          PagePresetTile(
            key: ValueKey(preset.id),
            preset: preset,
            width: tileWidth,
            selected: isSelected?.call(preset) ?? false,
            onTap: () => onTap(preset),
            onLongPress: onLongPress == null ? null : () => onLongPress!(preset),
          ),
      ],
    );
  }
}
