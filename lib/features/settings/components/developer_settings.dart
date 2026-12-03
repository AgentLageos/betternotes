import 'package:frognotes/core/providers/global_providers.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../l10n/app_localizations.dart';
import '../models/settings.dart';

class DeveloperSettings extends ConsumerStatefulWidget {
  const DeveloperSettings({super.key});

  @override
  ConsumerState<DeveloperSettings> createState() => _DeveloperSettingsState();
}

class _DeveloperSettingsState extends ConsumerState<DeveloperSettings> {
  //open android app settings
  Future<void> _openAppSettings() async {
    await openAppSettings();
  }


  @override
  Widget build(BuildContext context) {

    final settings = ref.watch(settingsProvider);

    final language = AppLocalizations.of(context)!;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          language.danger_zone,
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),

        SwitchListTile(
          title: Text(language.debug_mode),
          value: settings.debugMode,
          onChanged: (value) async {
            await ref.read(settingsProvider.notifier).setDebugMode(value);

          },
        ),

        SwitchListTile(
          title: Text(language.coarse_overview),
          subtitle: Text(language.coarse_overview_hint),
          value: settings.coarseOverview,
          onChanged: (value) async {
            await ref.read(settingsProvider.notifier).setCoarseOverview(value);
          },
        ),

        ListTile(
          title: Text(language.loaded_pages),
          subtitle: Text(language.loaded_pages_hint),
          trailing: DropdownButton<int>(
            value: settings.loadedPages,
            items: [
              for (final n in Settings.loadedPagesChoices) DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: (value) {
              if (value != null) ref.read(settingsProvider.notifier).setLoadedPages(value);
            },
          ),
        ),

        // Renderer choice (R11-02, D21): mesh by default, classic Dart renderer as fallback.
        ListTile(
          title: Text(language.renderer),
          subtitle: Text(language.renderer_hint),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<RendererChoice>(
            segments: [
              ButtonSegment(value: RendererChoice.mesh, label: Text(language.renderer_mesh)),
              ButtonSegment(value: RendererChoice.classic, label: Text(language.renderer_classic)),
            ],
            selected: {settings.renderer},
            onSelectionChanged: (selection) async {
              await ref.read(settingsProvider.notifier).setRenderer(selection.first);
            },
          ),
        ),
        const SizedBox(height: 12),

        // Old PDF import (pages as images) for comparison; the resolution only applies to it.
        SwitchListTile(
          title: Text(language.pdf_import_as_images),
          subtitle: Text(language.pdf_import_as_images_hint),
          value: settings.pdfImportAsImages,
          onChanged: (value) async {
            await ref.read(settingsProvider.notifier).setPdfImportAsImages(value);
          },
        ),
        if (settings.pdfImportAsImages) ...[
          ListTile(
            title: Text(language.pdf_resolution),
            subtitle: Text(language.pdf_resolution_hint),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<int>(
              segments: [
                for (final r in Settings.pdfResolutions)
                  ButtonSegment(value: r, label: Text('$r× (${r * 72} dpi)')),
              ],
              selected: {settings.pdfPixelsPerPoint},
              onSelectionChanged: (value) async {
                await ref.read(settingsProvider.notifier).setPdfPixelsPerPoint(value.first);
              },
            ),
          ),
        ],

        const SizedBox(height: 20),

        if (Platform.isAndroid)
        ListTile(
          title: Text(language.manage_app_permissions),
          trailing: const Icon(Icons.arrow_forward_ios),
          onTap: _openAppSettings,
        ),


      ],
    );
  }
}
