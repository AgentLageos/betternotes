import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/utils/build_color_tile.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/settings/components/page_preset_widgets.dart';
import 'package:frognotes/l10n/app_localizations.dart';

/// Creates or edits a custom page preset: size (common sizes or exact numbers), paper
/// color, line pattern, spacing, line color and width, with a live preview.
class PagePresetEditorPage extends ConsumerStatefulWidget {
  const PagePresetEditorPage({super.key, required this.initial});

  /// The preset to edit; a new preset is a custom [PagePreset] with an unused ID.
  final PagePreset initial;

  @override
  ConsumerState<PagePresetEditorPage> createState() => _PagePresetEditorPageState();
}

class _PagePresetEditorPageState extends ConsumerState<PagePresetEditorPage> {
  static const String customSize = 'custom';

  late PagePreset preset = widget.initial;
  late final nameController = TextEditingController(text: widget.initial.name);
  late final widthController = TextEditingController(text: _mm(widget.initial.width));
  late final heightController = TextEditingController(text: _mm(widget.initial.height));

  /// Selected paper size ID, or [customSize].
  late String sizeId = PaperSize.match(widget.initial.width, widget.initial.height)?.id ?? customSize;

  @override
  void dispose() {
    nameController.dispose();
    widthController.dispose();
    heightController.dispose();
    super.dispose();
  }

  static String _mm(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  void update(PagePreset p) => setState(() => preset = p);

  void setPaperSize(String id) {
    setState(() => sizeId = id);
    if (id == customSize) return;
    final paper = PaperSize.all.firstWhere((s) => s.id == id);
    final landscape = preset.isLandscape;
    final w = landscape ? paper.height : paper.width;
    final h = landscape ? paper.width : paper.height;
    widthController.text = _mm(w);
    heightController.text = _mm(h);
    update(preset.copyWith(width: w, height: h));
  }

  void setLandscape(bool landscape) {
    if (landscape == preset.isLandscape || preset.width == preset.height) return;
    widthController.text = _mm(preset.height);
    heightController.text = _mm(preset.width);
    update(preset.copyWith(width: preset.height, height: preset.width));
  }

  void setCustomSize() {
    final w = double.tryParse(widthController.text.replaceAll(',', '.'));
    final h = double.tryParse(heightController.text.replaceAll(',', '.'));
    if (w == null || h == null || w < 20 || h < 20 || w > 2000 || h > 2000) return;
    update(preset.copyWith(width: w, height: h));
  }

  void save() {
    final l = AppLocalizations.of(context)!;
    final name = nameController.text.trim().isEmpty ? l.preset_default_name : nameController.text.trim();
    ref.read(editorSetupProvider.notifier).savePagePreset(0, preset.copyWith(name: name, builtIn: false));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final wide = MediaQuery.of(context).size.width >= 800;

    final preview = AspectRatio(
      aspectRatio: 0.8,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: PagePresetThumbnail(preset: preset, trueScale: true),
      ),
    );

    final form = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: nameController,
          decoration: InputDecoration(labelText: l.preset_name, border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 24),
        Text(l.page_size, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: sizeId,
                decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                items: [
                  for (final s in PaperSize.all)
                    DropdownMenuItem(value: s.id, child: Text('${s.id}  (${_mm(s.width)} × ${_mm(s.height)} mm)')),
                  DropdownMenuItem(value: customSize, child: Text(l.preset_size_custom)),
                ],
                onChanged: (v) => setPaperSize(v ?? customSize),
              ),
            ),
            const SizedBox(width: 12),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.crop_portrait), tooltip: l.portrait),
                ButtonSegment(value: true, icon: const Icon(Icons.crop_landscape), tooltip: l.landscape),
              ],
              selected: {preset.isLandscape},
              onSelectionChanged: (v) => setLandscape(v.first),
            ),
          ],
        ),
        if (sizeId == customSize) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _numberField(widthController, '${l.width} (mm)')),
              const SizedBox(width: 12),
              Expanded(child: _numberField(heightController, '${l.height} (mm)')),
            ],
          ),
        ],
        const SizedBox(height: 12),
        buildColorTile(
          context: context,
          label: l.page_color,
          color: preset.pageColor,
          onColorPicked: (c) => update(preset.copyWith(pageColor: c)),
        ),
        const SizedBox(height: 16),
        Text(l.page_lines, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        SegmentedButton<PageLines>(
          segments: [
            ButtonSegment(value: PageLines.none, label: Text(l.page_lines_none)),
            ButtonSegment(value: PageLines.ruled, label: Text(l.page_lines_ruled)),
            ButtonSegment(value: PageLines.squared, label: Text(l.page_lines_squared)),
          ],
          selected: {preset.lines},
          onSelectionChanged: (v) => update(preset.copyWith(lines: v.first)),
        ),
        if (preset.lines != PageLines.none) ...[
          const SizedBox(height: 8),
          _sliderRow(
            label: l.preset_line_spacing,
            value: preset.spacing.clamp(1.0, 15.0),
            min: 1,
            max: 15,
            divisions: 28,
            text: '${_mm(preset.spacing)} mm',
            onChanged: (v) => update(preset.copyWith(spacing: v)),
          ),
          _sliderRow(
            label: l.preset_line_width,
            value: preset.lineWidth.clamp(0.05, 1.5),
            min: 0.05,
            max: 1.5,
            divisions: 29,
            text: preset.lineWidth.toStringAsFixed(2),
            onChanged: (v) => update(preset.copyWith(lineWidth: double.parse(v.toStringAsFixed(2)))),
          ),
          buildColorTile(
            context: context,
            label: l.background_lines_color,
            color: preset.lineColor,
            onColorPicked: (c) => update(preset.copyWith(lineColor: c)),
          ),
        ],
        if (!wide) ...[
          const SizedBox(height: 16),
          SizedBox(height: 360, child: preview),
        ],
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l.preset_edit_title),
        actions: [
          FilledButton.icon(onPressed: save, icon: const Icon(Icons.check), label: Text(l.save)),
          const SizedBox(width: 12),
        ],
      ),
      body: wide
          ? Row(
              children: [
                Expanded(flex: 3, child: form),
                const VerticalDivider(width: 1),
                Expanded(flex: 2, child: Center(child: preview)),
              ],
            )
          : form,
    );
  }

  Widget _numberField(TextEditingController controller, String label) => TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true),
        onChanged: (_) => setCustomSize(),
      );

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String text,
    required ValueChanged<double> onChanged,
  }) =>
      Row(
        children: [
          SizedBox(width: 140, child: Text(label)),
          Expanded(child: Slider(value: value, min: min, max: max, divisions: divisions, onChanged: onChanged)),
          SizedBox(width: 64, child: Text(text, textAlign: TextAlign.end)),
        ],
      );
}
