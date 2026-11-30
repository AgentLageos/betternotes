import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/features/editor/components/top_bar/editor_top_bar_panel.dart';
import 'package:frognotes/features/settings/components/toolbar_customize_page.dart';
import '../../../core/providers/global_providers.dart';
import '../../../l10n/app_localizations.dart';

class EditorSettings extends ConsumerWidget {
  const EditorSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(language.editor, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),

        // Preview of the toolbar (scrolls and selects like in the editor); its layout
        // is edited on its own page.
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: scheme.primary.withValues(alpha: 0.5), width: 2),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Padding(
            padding: EdgeInsets.all(8.0),
            child: EditorTopBarPanel(),
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune),
          title: Text(language.toolbar_customize),
          trailing: const Icon(Icons.arrow_forward_ios),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ToolbarCustomizePage()),
          ),
        ),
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
