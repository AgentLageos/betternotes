import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/settings/components/page_preset_editor_page.dart';
import 'package:frognotes/features/settings/components/page_preset_widgets.dart';
import 'package:frognotes/l10n/app_localizations.dart';

/// Opens the editor for a new custom preset based on [from] (default: A4 blank).
Future<void> createPagePreset(BuildContext context, {PagePreset? from}) {
  final l = AppLocalizations.of(context)!;
  final base = from ?? builtInPagePresets.first;
  final name = from == null ? l.preset_default_name : '${from.label(l)} (${l.preset_copy})';
  return Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => PagePresetEditorPage(initial: base.duplicate(name))),
  );
}

Future<void> editPagePreset(BuildContext context, PagePreset preset) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PagePresetEditorPage(initial: preset)),
    );

/// Long-press menu of a preset: edit / delete (custom presets only) and duplicate.
Future<void> showPagePresetActions(BuildContext context, WidgetRef ref, PagePreset preset) async {
  final l = AppLocalizations.of(context)!;
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(preset.label(l), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text(preset.description(l))),
          const Divider(height: 1),
          if (!preset.builtIn)
            ListTile(leading: const Icon(Icons.edit), title: Text(l.preset_edit),
                onTap: () => Navigator.pop(context, 'edit')),
          ListTile(leading: const Icon(Icons.copy), title: Text(l.preset_duplicate),
              onTap: () => Navigator.pop(context, 'duplicate')),
          if (!preset.builtIn)
            ListTile(leading: const Icon(Icons.delete_outline), title: Text(l.delete),
                onTap: () => Navigator.pop(context, 'delete')),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'edit':
      await editPagePreset(context, preset);
    case 'duplicate':
      await createPagePreset(context, from: preset);
    case 'delete':
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(l.preset_delete_confirm(preset.label(l))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(l.cancel)),
            TextButton(onPressed: () => Navigator.pop(context, true), child: Text(l.delete)),
          ],
        ),
      );
      if (ok == true) ref.read(editorSetupProvider.notifier).deletePagePreset(0, preset.id);
  }
}

/// Lists the custom page presets; new ones start blank or from a built-in preset.
class PagePresetsPage extends ConsumerWidget {
  const PagePresetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context)!;
    final custom = ref.watch(editorSetupProvider.select((s) => s[0].pagePresets));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(l.preset_custom_title)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createPagePreset(context),
        icon: const Icon(Icons.add),
        label: Text(l.preset_new),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          if (custom.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(l.preset_none_yet, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7))),
            )
          else
            PagePresetGrid(
              presets: custom,
              onTap: (p) => editPagePreset(context, p),
              onLongPress: (p) => showPagePresetActions(context, ref, p),
            ),
          const SizedBox(height: 32),
          Text(l.preset_start_from_builtin, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          PagePresetGrid(
            presets: builtInPagePresets,
            onTap: (p) => createPagePreset(context, from: p),
          ),
        ],
      ),
    );
  }
}
