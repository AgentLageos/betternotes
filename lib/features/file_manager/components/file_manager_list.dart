import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;



import '../../../core/providers/global_providers.dart';
import '../../../l10n/app_localizations.dart';

import '../providers/pdf_import_notifier.dart';
import '../thumbnails/document_thumbnails.dart';
import 'document_thumbnail.dart';
import 'pdf_import_banner.dart';

class FileManagerList extends ConsumerWidget implements PreferredSizeWidget {



  final VoidCallback onCancelSelection;
  final VoidCallback onDeleteSelected;
  final Function(Directory)? onLoadDir;
  final Function(FileSystemEntity)? onToggleSelection;

  final int mode;
  final List<FileSystemEntity> files;
  final Set<FileSystemEntity> selectedFiles;

  final Directory currentDir;

  /// The tab a note opens in.
  final int tabID;

  final height1 = 40.0;      //height of the upper container

  const FileManagerList({super.key,
    required this.tabID,
    required this.onCancelSelection,
    required this.onToggleSelection,
    required this.files,
    required this.mode,
    required this.selectedFiles,
    required this.onDeleteSelected,
    required this.onLoadDir,
    required this.currentDir,

  });


  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = ref.watch(settingsProvider.select((s) => s.fileManagerGrid));
    final locale = Localizations.localeOf(context).toString();
    if (grid) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 170,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.66,
        ),
        itemCount: files.length,
        itemBuilder: (context, index) => _gridItem(context, ref, files[index], locale),
      );
    }
    return ListView.builder(
      itemCount: files.length,
      itemBuilder: (context, index) => _listItem(context, ref, files[index], locale),
    );
  }

  static String _modifiedText(DateTime modified, String locale) =>
      DateFormat.yMMMd(locale).add_Hm().format(modified);

  /// Folder or file icon, for entries without a thumbnail and until it is ready.
  Widget _icon(BuildContext context, FileSystemEntity f, bool isDir, {double size = 24}) {
    final scheme = Theme.of(context).colorScheme;
    final lower = f.path.toLowerCase();
    final icon = isDir
        ? Icons.folder
        : lower.endsWith('.bnf') || lower.endsWith('.bnf2')
            ? Icons.description_outlined
            : lower.endsWith('.pdf')
                ? Icons.picture_as_pdf_outlined
                : Icons.insert_drive_file_outlined;
    return Icon(icon, size: size, color: isDir ? scheme.primary : scheme.onSurfaceVariant);
  }

  Widget _listItem(BuildContext context, WidgetRef ref, FileSystemEntity f, String locale) {
    final isDir = FileSystemEntity.isDirectorySync(f.path);
    final isSelected = selectedFiles.contains(f);
    final modified = isDir ? null : _modified(f);
    final icon = _icon(context, f, isDir);
    return ListTile(
      leading: SizedBox(
        width: 40,
        height: 48,
        child: !isDir && DocumentThumbnails.supports(f.path)
            ? DocumentThumbnail(path: f.path, modified: modified, borderRadius: 3, placeholder: Center(child: icon))
            : Center(child: icon),
      ),
      title: Text(
        p.basename(f.path),
        style: TextStyle(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        ),
      ),
      subtitle: modified == null ? null : Text(_modifiedText(modified, locale)),
      tileColor: isSelected ? Theme.of(context).colorScheme.primaryContainer.withAlpha(128) : null,
      onLongPress: () => _onLongPress(context, ref, f),
      onTap: () => _onTap(context, ref, f, isDir),
    );
  }

  Widget _gridItem(BuildContext context, WidgetRef ref, FileSystemEntity f, String locale) {
    final scheme = Theme.of(context).colorScheme;
    final isDir = FileSystemEntity.isDirectorySync(f.path);
    final isSelected = selectedFiles.contains(f);
    final modified = isDir ? null : _modified(f);
    final radius = BorderRadius.circular(12);

    final Widget preview;
    if (isDir) {
      preview = Center(child: _icon(context, f, true, size: 88));
    } else {
      final placeholder = Center(
        child: AspectRatio(
          aspectRatio: 1 / 1.414,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Center(child: _icon(context, f, false, size: 36)),
          ),
        ),
      );
      preview = DocumentThumbnails.supports(f.path)
          ? DocumentThumbnail(path: f.path, modified: modified, placeholder: placeholder)
          : placeholder;
    }

    return Material(
      color: isSelected ? scheme.primaryContainer.withAlpha(160) : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onLongPress: () => _onLongPress(context, ref, f),
        onTap: () => _onTap(context, ref, f, isDir),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    preview,
                    if (mode == 1)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: Icon(
                          isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                          color: isSelected ? scheme.primary : scheme.outline,
                          shadows: [Shadow(color: scheme.surface, blurRadius: 4)],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                p.basename(f.path),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
              if (modified != null)
                Text(
                  _modifiedText(modified, locale),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static DateTime? _modified(FileSystemEntity f) {
    try {
      return f.statSync().modified;
    } catch (_) {
      return null;
    }
  }

  void _onLongPress(BuildContext context, WidgetRef ref, FileSystemEntity f) {    //long press enables the selection mode
    if (blockedByPdfImport(context, ref)) return;                       //no file operations during a PDF import
    if (files.isNotEmpty) {onToggleSelection?.call(f);}                 //has to be in if to make sure its not null
  }

  Future<void> _onTap(BuildContext context, WidgetRef ref, FileSystemEntity f, bool isDir) async {
    if (mode==1) {
      if (files.isNotEmpty) {onToggleSelection?.call(f);}                 //has to be in if to make sure its not null
    } else if (isDir) {
      onLoadDir?.call(Directory(f.path));
    } else if (f.path.endsWith('.bnf') || f.path.endsWith('.bnf2')) {
      if (blockedByPdfImport(context, ref)) return;
      final stringFile = f.path;

      // Opening turns this tab into the editor, so this file manager (and its context)
      // is gone afterwards; the navigator is kept to close the loading page.
      final navigator = Navigator.of(context);
      navigator.push(MaterialPageRoute(builder: (_) => const LoadingPage()),);

      try {
        await ref.read(tabsProvider.notifier).openDocument(tabID, stringFile);    //false: the file is gone
      } catch (e) {
        print("file_manager_list: open failed: $e");
        navigator.pop();       //close the loading page
        if (context.mounted) await _showOpenErrorDialog(context, e);
        return;
      }
      navigator.pop();         //close the loading page

    } else if (f.path.toLowerCase().endsWith('.pdf')) {
      if (blockedByPdfImport(context, ref)) return;      //one import at a time
      final shouldImport = await _showImportPdfDialog(context);
      if (!shouldImport) return;
      // Runs in pdfImportProvider; the file manager shows its progress in a banner.
      ref.read(pdfImportProvider.notifier).start(f.path);
    }
  }

  Future<bool> _showImportPdfDialog(BuildContext context) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(

          title: Text(AppLocalizations.of(context)!.import_pdf_title),
          content: Text(AppLocalizations.of(context)!.import_pdf_question),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context)!.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(AppLocalizations.of(context)!.import_action),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }


  Future<void> _showOpenErrorDialog(BuildContext context, Object error) async {
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(AppLocalizations.of(context)!.open_failed),
          content: Text(AppLocalizations.of(context)!.open_failed_message(error.toString())),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(AppLocalizations.of(context)!.ok),
            ),
          ],
        );
      },
    );
  }


  @override
  Size get preferredSize => Size.fromHeight(height1); // any height
}


/// Spinner shown while a note opens.
class LoadingPage extends StatelessWidget {
  const LoadingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}
