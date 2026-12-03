import 'package:frognotes/core/providers/global_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../models/settings.dart';

class GeneralSettings extends ConsumerWidget {
  GeneralSettings({super.key});


  final languages = [
    'en',
    'de',
  ];





  @override
  Widget build(BuildContext context, WidgetRef ref) {

    final language = AppLocalizations.of(context)!;

    final selectedLanguage = ref.watch(settingsProvider).language.toString();


    return ListView(
      padding: const EdgeInsets.all(16),
      children: [

        Text(
          language.general,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 20),

        ListTile(
          title: Text(language.language),
          subtitle: Text(selectedLanguage),

          trailing: PopupMenuButton<String>(
            icon: const Icon(Icons.arrow_drop_down),
            onSelected: (value) {

              ref.read(settingsProvider.notifier).setLanguage(value);

            },
            itemBuilder: (context) {
              return languages.map((language) {
                return PopupMenuItem(
                  value: language,
                  child: Text(language),
                );
              }).toList();
            },
          ),
        ),





        ListTile(
          title: Text(language.loaded_document_tabs),
          subtitle: Text(language.loaded_document_tabs_hint),
          trailing: DropdownButton<int>(
            value: ref.watch(settingsProvider.select((s) => s.loadedDocumentTabs)),
            items: [
              for (final n in Settings.loadedDocumentTabsChoices) DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: (value) {
              if (value != null) ref.read(settingsProvider.notifier).setLoadedDocumentTabs(value);
            },
          ),
        ),

        ListTile(
          title: Text(language.thumbnail_page),
          subtitle: Text(language.thumbnail_page_hint),
          trailing: DropdownButton<ThumbnailPage>(
            value: ref.watch(settingsProvider.select((s) => s.thumbnailPage)),
            items: [
              DropdownMenuItem(value: ThumbnailPage.first, child: Text(language.thumbnail_first_page)),
              DropdownMenuItem(value: ThumbnailPage.last, child: Text(language.thumbnail_last_page)),
            ],
            onChanged: (value) {
              if (value != null) ref.read(settingsProvider.notifier).setThumbnailPage(value);
            },
          ),
        ),
      ],
    );
  }
}
