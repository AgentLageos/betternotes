import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/l10n/app_localizations.dart';
import 'package:path/path.dart' as p;

class RenameButton extends ConsumerWidget {
  final Function(Directory) onLoadDir;
  final dynamic currentDir;
  final FileSystemEntity entity;
  final void Function(int) onSetMode;


  const RenameButton({
    super.key,
    required this.currentDir,
    required this.onLoadDir,
    required this.entity,
    required this.onSetMode,
  });



  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      color: Theme.of(context).colorScheme.onPrimary,
      icon: Icon(Icons.drive_file_rename_outline),
      onPressed: () async {
        if (blockedByOpenTab(context, ref, [entity])) return;
        final existingNames = await _getExistingDocumentNames();
        if (!context.mounted) return;
        _showRenameDialog(context, existingNames);

      },
    );
  }

  Future<List<String>> _getExistingDocumentNames() async {
    final docDir = Directory('${currentDir.path}');

    if (!await docDir.exists()) {
      await docDir.create(recursive: true);
    }

    final files = docDir.listSync();
    return files
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .toList();
  }





  void _showRenameDialog(BuildContext context, List<String> existingNames) {
    final controller = TextEditingController();
    String? errorText;

    final text = AppLocalizations.of(context)!;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(text.rename),
            content: TextField(
              controller: controller,
              decoration: InputDecoration(
                labelText: text.new_name,
                errorText: errorText,
              ),
              autofocus: true,
            ),
            actions: [
              TextButton(
                onPressed: () {
                  final name = controller.text.trim();

                  if (name.isEmpty) {
                    setState(() => errorText = text.name_cannot_be_empty);
                  } else if (existingNames.contains("$name.bnf")) {
                    setState(() => errorText = '"$name" ${text.already_exists}');
                  } else {
                    Navigator.of(context).pop();
                    renameFile(name).then((_) {
                      onSetMode(0);
                      onLoadDir(currentDir);
                    });
                  }
                },
                child: Text(text.ok),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> renameFile(String name) async {



    if (entity is File) {
      final file = entity as File;

      final String newFilePath;
      if (file.toString().contains(".bnf")) {
        newFilePath = p.join(currentDir.path, '$name.bnf');                         //put together new file name
      } else {
        newFilePath = p.join(currentDir.path, name);
      }


      try {
        // rename the file
        await file.rename(newFilePath);
        onLoadDir(currentDir);
      } catch (e) {
        print('Error renaming the file: $e');
      }





    } else if (entity is Directory ){
      final dir = entity as Directory;

      final newFilePath = p.join(currentDir.path, name);                         //put together new dir name

      try {
        // rename the file
        await dir.rename(newFilePath);
        onLoadDir(currentDir);
      } catch (e) {
        print('Error renaming the file: $e');
      }
    }
    else {
      print('Die angegebene Entity ist unbekannt.');
    }
  }

}



