import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/features/editor/components/top_bar/editor_top_bar_panel.dart';
import 'package:frognotes/features/settings/components/tools_settings.dart';
import '../../../core/providers/global_providers.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart' show maxToolbarEntries;
import '../../../l10n/app_localizations.dart';

final editorIndex = 0;

class EditorSettings extends ConsumerWidget {
  const EditorSettings({super.key});



  @override
  Widget build(BuildContext context, WidgetRef ref) {

    final language = AppLocalizations.of(context)!;


    final setup = ref.watch(editorSetupProvider)[0];

    final editorIndex = 0;

    return ListView(

      padding: const EdgeInsets.all(16),

      children: [
        Text(language.editor, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),),

        const SizedBox(height: 20),

        Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5), width: 2,), borderRadius: BorderRadius.circular(8)),
          child: Padding(
            padding: const EdgeInsets.all(8.0),
            child: EditorTopBarPanel(),
          ),
        ),

        const SizedBox(height: 12),
        ResizableToolbar(),
        const SizedBox(height: 10),

        ListTile(
          title: Text(language.customize_tools),
          trailing: const Icon(Icons.arrow_forward_ios),
          onTap: () {Navigator.push(context, MaterialPageRoute(builder: (context) => ToolSelectorPage(),),);},
        ),

        const SizedBox(height: 12),
        _NumberSettingRow(label: language.number_of_widths, initialValue: setup.widths.length, onChanged: (val) => ref.read(editorSetupProvider.notifier).setAmountOfWidths(editorIndex, val)),
        const SizedBox(height: 12),
        _NumberSettingRow(label: language.number_of_colors, initialValue: setup.colors.length, onChanged: (val) => ref.read(editorSetupProvider.notifier).setAmountOfColors(editorIndex, val)),
        const SizedBox(height: 12),

        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(language.selection_highlight),
          subtitle: Text(language.selection_highlight_hint),
          value: ref.watch(settingsProvider.select((s) => s.selectionHighlight)),
          onChanged: (value) => ref.read(settingsProvider.notifier).setSelectionHighlight(value),
        ),

      ],
    );
  }
}

/// Label with a `–  n  +` stepper. Applies instantly; the number can also be
/// typed (applied on Enter or when the field loses focus). Clamped to [min]..[max].
class _NumberSettingRow extends StatefulWidget {
  final String label;
  final int initialValue;
  final int min;
  final int max;
  final Function(int) onChanged;

  const _NumberSettingRow({
    required this.label,
    required this.initialValue,
    this.min = 1,
    this.max = maxToolbarEntries,
    required this.onChanged,
  });

  @override
  State<_NumberSettingRow> createState() => _NumberSettingRowState();
}

class _NumberSettingRowState extends State<_NumberSettingRow> {
  late final TextEditingController controller = TextEditingController(text: '${widget.initialValue}');
  final FocusNode focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    focusNode.addListener(() {
      if (!focusNode.hasFocus) _submit(controller.text);
    });
  }

  @override
  void didUpdateWidget(covariant _NumberSettingRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!focusNode.hasFocus && controller.text != '${widget.initialValue}') {
      controller.text = '${widget.initialValue}';
    }
  }

  @override
  void dispose() {
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }

  void _set(int value) {
    value = value.clamp(widget.min, widget.max);
    controller.text = '$value';
    if (value != widget.initialValue) widget.onChanged(value);
  }

  void _submit(String text) {
    final number = int.tryParse(text);
    _set(number ?? widget.initialValue);
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.initialValue;
    return Row(
      children: [
        Expanded(child: Text(widget.label)),
        IconButton.outlined(
          icon: const Icon(Icons.remove),
          onPressed: value > widget.min ? () => _set(value - 1) : null,
        ),
        SizedBox(
          width: 64,
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            onSubmitted: _submit,
            decoration: const InputDecoration(isDense: true, border: InputBorder.none),
          ),
        ),
        IconButton.outlined(
          icon: const Icon(Icons.add),
          onPressed: value < widget.max ? () => _set(value + 1) : null,
        ),
      ],
    );
  }
}




// Zielseite
class AdvancedSettingsPage extends StatelessWidget {
  const AdvancedSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context)!.advanced_settings),
      ),
      body: Center(
        child: Text(AppLocalizations.of(context)!.more_settings_here),
      ),
    );
  }
}



double measureTextWidth(String text, TextStyle style) {
  final tp = TextPainter(
    text: TextSpan(text: text, style: style),
    maxLines: 1,
    textDirection: TextDirection.ltr,
  )..layout();

  return tp.width;
}

class ResizableToolbar extends ConsumerStatefulWidget {
  const ResizableToolbar({super.key});

  @override
  ConsumerState<ResizableToolbar> createState() => _ResizableToolbarState();
}

class _ResizableToolbarState extends ConsumerState<ResizableToolbar> {
  late List<double> spaces = ref.read(editorSetupProvider)[editorIndex].spaces;

  late List<double> splits = [spaces[0], spaces[1]+spaces[0], spaces[2]+spaces[1]+spaces[0]];

  @override
  Widget build(BuildContext context) {

    final language = AppLocalizations.of(context)!;


    List<String> titles = [language.tools, language.widths, language.colors, language.undo_redo];
    const textStyle = TextStyle(fontWeight: FontWeight.bold);
    final minWidths = [50, 50, 50, 50];


    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;

        return SizedBox(
          height: 48,
          width: w,
          child: Stack(
            children: [
              // Panels
              Row(
                children: List.generate(4, (i) {
                  final widths = [splits[0], splits[1] - splits[0], splits[2] - splits[1], 1 - splits[2],];
                  return SizedBox(
                    width: widths[i] * w,
                    child: Container(
                      alignment: Alignment.center,
                      color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.3),
                      child: Text(
                        titles[i],
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: textStyle,
                      ),
                    ),
                  );
                }),
              ),

              // Divider Overlay
              ...List.generate(3, (i) {
                double left = splits[i] * w;

                return StatefulBuilder(
                  builder: (context, setDividerState) {
                    return Positioned(
                      left: left - 5,
                      top: 0,
                      bottom: 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onHorizontalDragUpdate: (details) {
                          double newLeft = left + details.delta.dx;

                          final leftEdge =
                          i == 0 ? 0.0 : splits[i - 1] * w;
                          final rightEdge =
                          i == splits.length - 1 ? w : splits[i + 1] * w;

                          //check min width
                          if (newLeft - leftEdge < minWidths[i]) {
                            newLeft = leftEdge + minWidths[i];
                          }
                          if (rightEdge - newLeft < minWidths[i + 1]) {
                            newLeft = rightEdge - minWidths[i + 1];
                          }

                          setDividerState(() {
                            left = newLeft;
                          });

                          setState(() {
                            splits[i] = left / w;//live adjust panels
                          });
                        },
                        onHorizontalDragEnd: (details) {
                          print(splits);
                          ref.read(editorSetupProvider.notifier).setSpaces(editorIndex, [splits[0], splits[1]-splits[0], splits[2]-splits[1], 1-splits[2]]);
                        },
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeColumn,
                          child: Container(
                            width: 20,
                            color: Theme.of(context).colorScheme.onPrimaryContainer.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    );
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }
}