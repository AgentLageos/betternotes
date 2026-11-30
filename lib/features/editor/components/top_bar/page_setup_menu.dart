import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/utils/build_color_tile.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/settings/components/page_preset_widgets.dart';
import 'package:frognotes/l10n/app_localizations.dart';

/// Page setup of the open document: pick a preset, or set size, lines and color by hand
/// ("Custom"), then apply it to the current page or to all pages.
class PageSetupMenu extends ConsumerStatefulWidget {
  final void Function(String) onSelected;

  const PageSetupMenu({super.key, required this.docID, required this.onSelected});

  final int docID;

  @override
  ConsumerState<PageSetupMenu> createState() => _PageSetupMenuState();
}

class _PageSetupMenuState extends ConsumerState<PageSetupMenu> {
  late TextEditingController heightController;
  late TextEditingController widthController;
  late TextEditingController vertSpacingController;
  late TextEditingController horiSpacingController;
  late Color newColor;

  /// The chosen preset; null when the custom values are used.
  PagePreset? selected;
  bool customOpen = false;

  late final List<PagePreset> presets = [
    ...builtInPagePresets,
    ...ref.read(editorSetupProvider)[0].pagePresets,
  ];

  PageModel get page {
    final doc = ref.read(documentProvider(widget.docID));
    return doc.currentPage ?? doc.defaultPage;
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void initState() {
    super.initState();
    final p = page;
    heightController = TextEditingController(text: _num(p.pageHeight));
    widthController = TextEditingController(text: _num(p.pageWidth));
    vertSpacingController = TextEditingController(text: p.verticalSpaces.isNotEmpty ? _num(p.verticalSpaces.first) : '');
    horiSpacingController = TextEditingController(text: p.horizontalSpaces.isNotEmpty ? _num(p.horizontalSpaces.first) : '');
    newColor = p.pageColor;
    selected = presets.where((preset) => preset.matches(p)).firstOrNull;
  }

  @override
  void dispose() {
    heightController.dispose();
    widthController.dispose();
    vertSpacingController.dispose();
    horiSpacingController.dispose();
    super.dispose();
  }

  /// The change to apply, or null (and a message) if the custom values are invalid.
  PageModel Function(PageModel)? _change() {
    final preset = selected;
    if (preset != null) return preset.applyTo;

    double? parse(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.'));
    final height = parse(heightController);
    final width = parse(widthController);
    if (height == null || width == null || height < 20 || width < 20) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.invalid_input)));
      return null;
    }
    final vert = parse(vertSpacingController) ?? 0;
    final hori = parse(horiSpacingController) ?? 0;
    final color = newColor;
    return (PageModel p) {
      // Keep the page's line color and width.
      final lineColor = p.backgroundStrokes.isNotEmpty ? p.backgroundStrokes.first.color : Colors.grey;
      final lineWidth = p.backgroundStrokes.isNotEmpty ? p.backgroundStrokes.first.width : 0.4;
      return p
          .copyWith(pageWidth: width, pageHeight: height, pageColor: color, horizontalSpaces: [hori], verticalSpaces: [vert])
          .withBackgroundSpacing([hori], [vert], lineColor, lineWidth);
    };
  }

  Future<void> _apply({required bool allPages}) async {
    final change = _change();
    if (change == null) return;
    final notifier = ref.read(documentProvider(widget.docID).notifier);
    final doc = ref.read(documentProvider(widget.docID));
    Navigator.of(context).pop();
    if (allPages) {
      await notifier.applyPageSetupToAll(change, defaultPage: change(doc.defaultPage));
    } else {
      final current = doc.currentPage;
      if (current != null) await notifier.applyPageSetup(current.pageID, change);
    }
  }

  void _customEdited() {
    if (selected != null) setState(() => selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context)!;
    final mq = MediaQuery.of(context);
    final p = page;

    Widget numberRow(String label, TextEditingController controller, String hint) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => _customEdited(),
                  decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder(), isDense: true),
                ),
              ),
            ],
          ),
        );

    return MediaQuery.removeViewInsets(
      context: context,
      removeBottom: true,
      child: Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: mq.size.height * 0.9, maxWidth: mq.size.width * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                alignment: Alignment.centerLeft,
                child: Text(text.page_setup, style: const TextStyle(fontSize: 20)),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PagePresetGrid(
                        presets: presets,
                        tileWidth: 120,
                        isSelected: (preset) => identical(preset, selected),
                        onTap: (preset) => setState(() => selected = preset),
                      ),
                      const SizedBox(height: 12),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: Text(text.preset_size_custom),
                        subtitle: selected == null ? Text(text.preset_custom_in_use) : null,
                        initiallyExpanded: customOpen,
                        onExpansionChanged: (v) => customOpen = v,
                        children: [
                          numberRow(text.width, widthController, _num(p.pageWidth)),
                          numberRow(text.height, heightController, _num(p.pageHeight)),
                          numberRow(text.horizontal_space, horiSpacingController, '0'),
                          numberRow(text.vertical_space, vertSpacingController, '0'),
                          buildColorTile(
                            context: context,
                            label: text.background_color,
                            color: newColor,
                            onColorPicked: (color) {
                              setState(() => newColor = color);
                              _customEdited();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(text.cancel)),
                    OutlinedButton(onPressed: () => _apply(allPages: true), child: Text(text.apply_to_all_pages)),
                    FilledButton(onPressed: () => _apply(allPages: false), child: Text(text.apply_to_this_page)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
