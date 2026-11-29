import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;


import 'package:betternotes/features/editor/editor_screen.dart';

import '../../../core/providers/global_providers.dart';
import '../../../l10n/app_localizations.dart';

import '../providers/pdf_import_notifier.dart';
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

  final height1 = 40.0;      //height of the upper container

  const FileManagerList({super.key,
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
  Widget build(BuildContext context, WidgetRef ref) {    return ListView.builder(

      itemCount: files.length,
      itemBuilder: (context, index) {
        final f = files[index];
        final isDir = FileSystemEntity.isDirectorySync(f.path);
        final isSelected = selectedFiles.contains(f);

        return ListTile(
          leading: Icon(
            isDir ? Icons.folder : Icons.insert_drive_file,
          ),
          title: Text(
            p.basename(f.path),
            style: TextStyle(
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          tileColor: isSelected ? Theme.of(context).colorScheme.primaryContainer.withAlpha(128) : null,

          onLongPress: () {                                                     //when user long presses on content, the selection mode is enabled
            if (blockedByPdfImport(context, ref)) return;                       //no file operations during a PDF import
            if (files.isNotEmpty) {onToggleSelection?.call(f);}                 //has to be in if to make sure its not null
          },
          onTap: () async {
            if (mode==1) {
              if (files.isNotEmpty) {onToggleSelection?.call(f);}                 //has to be in if to make sure its not null
            } else if (isDir) {
              onLoadDir?.call(Directory(f.path));
            } else if (f.path.endsWith('.bnf') || f.path.endsWith('.bnf2')) {
              if (blockedByPdfImport(context, ref)) return;
              final stringFile = f.path;

              Navigator.push(context, MaterialPageRoute(builder: (_) => const LoadingPage()),);

              final int? docID;
              try {
                docID = await ref.read(openDocumentsProvider.notifier).open(stringFile);
              } catch (e) {
                print("file_manager_list: open failed: $e");
                if (context.mounted) {
                  Navigator.pop(context);       //close the loading page
                  await _showOpenErrorDialog(context, e);
                }
                return;
              }
              if (docID != null) {
                ref.read(activeDocumentProvider.notifier).set(docID);
                unawaited(ref.read(documentProvider(docID).notifier).loadWindowPages());    //pages load while the editor opens
              }

              if (!context.mounted) return;
              if (docID == null) {
                Navigator.pop(context);         //close the loading page, the file is gone
                return;
              }
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (context) => Editor()),
              );

            } else if (f.path.toLowerCase().endsWith('.pdf')) {
              if (blockedByPdfImport(context, ref)) return;      //one import at a time
              final shouldImport = await _showImportPdfDialog(context);
              if (!shouldImport) return;
              // Runs in pdfImportProvider; the file manager shows its progress in a banner.
              ref.read(pdfImportProvider.notifier).start(f.path);
            }

          },
        );
      },
    );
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
