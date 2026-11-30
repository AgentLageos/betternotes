import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/l10n/app_localizations.dart';
import 'package:path/path.dart' as p;

class DeleteButton extends ConsumerWidget {
  final VoidCallback onDeleteSelected;
  final Set<FileSystemEntity> selectedFiles;


  const DeleteButton({
    super.key,
    required this.onDeleteSelected,
    required this.selectedFiles,

  });



@override
  Widget build(BuildContext context, WidgetRef ref) {

  final text = AppLocalizations.of(context)!;

  final String string;
  if (selectedFiles.length>1) {
    string='${selectedFiles.length} ${text.elements}';
  }else {
    string = "\"${p.basename(selectedFiles.first.path)}\"";
  }
    return IconButton(
      color: Theme.of(context).colorScheme.onPrimary,
      onPressed: () async {
        if (blockedByOpenTab(context, ref, selectedFiles)) return;
        _showDeleteDialog(context, string);
      },
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 30),
      ),
      icon: Icon(Icons.delete),
    );
  }

  void _showDeleteDialog(BuildContext context, String string) {
    final text = AppLocalizations.of(context)!;
    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text('${text.delete} $string?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(text.cancel),
              ),
              TextButton(
                onPressed: () {
                  onDeleteSelected();
                  Navigator.of(context).pop();
                },
                child: Text(text.ok),
              ),
            ],
          ),
        );
      },
    );
  }
}
