import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/core/utils/build_color_tile.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/settings/components/page_preset_widgets.dart';
import 'package:frognotes/features/settings/components/page_presets_page.dart';
import '../../../core/providers/global_providers.dart';
import '../../../l10n/app_localizations.dart';

/// Page setup of new documents (as presets) and page number display.
class DocumentSettings extends ConsumerWidget {
  const DocumentSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final setup = ref.watch(editorSetupProvider)[0];
    final settings = ref.watch(settingsProvider);
    final presets = [...builtInPagePresets, ...setup.pagePresets];

    Widget header(String text) => Padding(
          padding: const EdgeInsets.only(top: 28, bottom: 4),
          child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(l.document, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),

        header(l.preset_new_documents),
        Text(l.preset_new_documents_hint, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7))),
        const SizedBox(height: 12),
        PagePresetGrid(
          presets: presets,
          isSelected: (p) => p.matches(setup.defaultPage),
          onTap: (p) => ref.read(editorSetupProvider.notifier).applyPresetToDefaultPage(0, p),
          onLongPress: (p) => showPagePresetActions(context, ref, p),
        ),
        if (!presets.any((p) => p.matches(setup.defaultPage)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l.preset_current_custom, style: TextStyle(fontSize: 12, color: scheme.onSurface.withValues(alpha: 0.7))),
          ),

        header(l.page_numbers),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(l.show_page_numbers),
          value: settings.showPageNumbers,
          onChanged: (v) => ref.read(settingsProvider.notifier).setShowPageNumbers(v),
        ),
        if (settings.showPageNumbers)
          buildColorTile(
            context: context,
            label: l.page_number_color,
            color: settings.pageNumberColor,
            onColorPicked: (c) => ref.read(settingsProvider.notifier).setPageNumberColor(c),
          ),

        header(l.advanced),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.dashboard_customize_outlined),
          title: Text(l.preset_custom_title),
          subtitle: Text(l.preset_custom_hint),
          trailing: const Icon(Icons.arrow_forward_ios),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PagePresetsPage())),
        ),
      ],
    );
  }
}
