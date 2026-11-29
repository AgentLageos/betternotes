import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Copies files and folders from the notes folder to a folder the user picked
/// (`FilePicker.pickDirectory`). Never overwrites anything in the target: on a name clash the copy
/// gets a new name.
///
/// - Android: [target] is a `content://` tree URI from the Storage Access Framework. The copy runs
///   in Kotlin (`MainActivity`, channel `betternotes/export`), which creates the files and folders
///   through `DocumentsContract` and reads the sources from their paths, so no file content crosses
///   the channel and no storage permission is needed. The provider picks the new name on a clash
///   (usually `name (1).ext`).
/// - Other platforms: [target] is a `file` URI; copied with `dart:io` ([copyEntitiesToDirectory]).
///
/// Returns a name for the target folder to show to the user.
Future<String> exportEntities(List<FileSystemEntity> entities, Uri target) async {
  if (target.scheme == 'content') {
    final name = await _channel.invokeMethod<String>('exportToTree', {
      'treeUri': target.toString(),
      'paths': [for (final e in entities) e.path],
    });
    return name ?? target.toString();
  }
  final dir = p.normalize(target.toFilePath());
  await copyEntitiesToDirectory(entities, dir);
  return dir;
}

const _channel = MethodChannel('betternotes/export');

/// Copies [entities] (files and folders, recursively) into [targetDir]. A name that already exists
/// there gets a counter ([freeName]), the same rule as import and as Android's export; inside a
/// newly created folder there are no clashes.
Future<void> copyEntitiesToDirectory(List<FileSystemEntity> entities, String targetDir) async {
  for (final entity in entities) {
    final name = await freeName(targetDir, p.basename(entity.path));
    await _copy(entity, p.join(targetDir, name));
  }
}

Future<void> _copy(FileSystemEntity entity, String destination) async {
  if (entity is File) {
    await entity.copy(destination);
  } else if (entity is Directory) {
    await Directory(destination).create();
    await for (final item in entity.list(followLinks: false)) {
      await _copy(item, p.join(destination, p.basename(item.path)));
    }
  }
}

/// [name], or [name] with a counter before the extension (`name (1).ext`, `name (2).ext`, …, like
/// Android's document providers), whichever doesn't exist in [dir] yet. Used by import and export.
Future<String> freeName(String dir, String name) async {
  var candidate = name;
  final base = p.basenameWithoutExtension(name);
  final extension = p.extension(name);
  for (var counter = 1;
      await FileSystemEntity.type(p.join(dir, candidate), followLinks: false) !=
          FileSystemEntityType.notFound;
      counter++) {
    candidate = '$base ($counter)$extension';
  }
  return candidate;
}
