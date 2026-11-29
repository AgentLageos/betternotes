import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// One file or folder in the backup folder.
class BackupEntry {
  const BackupEntry({required this.id, required this.name, required this.isDirectory, this.size = 0, this.modified = 0});

  /// Opaque ID for the other [BackupTarget] calls (a path on desktop, a document URI on Android).
  final String id;
  final String name;
  final bool isDirectory;
  final int size;

  /// Last modification, milliseconds since the epoch (0 if unknown).
  final int modified;
}

/// The folder backups go to (P6-07), reduced to the few operations the backup needs, so the sync
/// logic (`backup_sync.dart`) is the same on all platforms and can be tested on desktop.
///
/// - Desktop: [DirectoryBackupTarget], plain `dart:io`.
/// - Android: [SafBackupTarget], a folder picked through the Storage Access Framework; the work
///   runs in Kotlin (`MainActivity`, channel `betternotes/backup`). File contents never cross the
///   channel: Kotlin copies between the app's file paths and the documents.
abstract class BackupTarget {
  /// The folder the user picked.
  String get pickedId;

  /// The files and folders directly in folder [dirID]. Throws if it can't be read.
  Future<List<BackupEntry>> list(String dirID);

  /// Creates folder [name] in [parentID] and returns its ID.
  Future<String> createDirectory(String parentID, String name);

  /// Copies the local file [sourcePath] to [name] in [parentID], replacing [existingID] (the
  /// entry named [name], if any). The old copy is only replaced once the new one is complete
  /// (written under a temporary name first, where the provider allows renaming).
  Future<void> writeFile(String parentID, String name, String sourcePath, String? existingID);

  /// Copies file [id] to the local path [destinationPath] (overwriting it).
  Future<void> readFile(String id, String destinationPath);

  /// Deletes file or folder [id] (folders with their contents).
  Future<void> delete(String id);

  /// A name for the picked folder to show to the user.
  Future<String> displayName();
}

/// Suffix of the temporary name a file is written under before it replaces the old copy. Leftovers
/// (from a crash mid-copy) are deleted by the next backup and skipped by restore.
const backupTempSuffix = '.bnbackup-tmp';

/// [BackupTarget] for a local folder (desktop).
class DirectoryBackupTarget implements BackupTarget {
  DirectoryBackupTarget(String path) : pickedId = p.normalize(path);

  @override
  final String pickedId;

  @override
  Future<List<BackupEntry>> list(String dirID) async {
    final entries = <BackupEntry>[];
    await for (final entity in Directory(dirID).list(followLinks: false)) {
      final stat = await entity.stat();
      if (stat.type == FileSystemEntityType.directory) {
        entries.add(BackupEntry(id: entity.path, name: p.basename(entity.path), isDirectory: true));
      } else if (stat.type == FileSystemEntityType.file) {
        entries.add(BackupEntry(
          id: entity.path,
          name: p.basename(entity.path),
          isDirectory: false,
          size: stat.size,
          modified: stat.modified.millisecondsSinceEpoch,
        ));
      }
    }
    return entries;
  }

  @override
  Future<String> createDirectory(String parentID, String name) async {
    final dir = Directory(p.join(parentID, name));
    await dir.create();
    return dir.path;
  }

  @override
  Future<void> writeFile(String parentID, String name, String sourcePath, String? existingID) async {
    final destination = p.join(parentID, name);
    final temp = File('$destination$backupTempSuffix');
    await File(sourcePath).copy(temp.path);
    await temp.rename(destination);
  }

  @override
  Future<void> readFile(String id, String destinationPath) async {
    await File(id).copy(destinationPath);
  }

  @override
  Future<void> delete(String id) async {
    final type = await FileSystemEntity.type(id, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(id).delete(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      await File(id).delete();
    }
  }

  @override
  Future<String> displayName() async => pickedId;
}

/// [BackupTarget] for a folder picked through the Storage Access Framework (Android). [pickedId]
/// is the tree URI; the app keeps a persistable permission for it ([persistPermission]).
class SafBackupTarget implements BackupTarget {
  SafBackupTarget(this.treeUri);

  final String treeUri;

  static const _channel = MethodChannel('betternotes/backup');

  /// Keeps read / write access to [treeUri] across restarts (`takePersistableUriPermission`).
  static Future<void> persistPermission(String treeUri) =>
      _channel.invokeMethod('persistPermission', {'treeUri': treeUri});

  /// Gives up the access to [treeUri] (when the backup folder is removed or replaced).
  static Future<void> releasePermission(String treeUri) =>
      _channel.invokeMethod('releasePermission', {'treeUri': treeUri});

  /// The document URI of the picked folder itself.
  @override
  String get pickedId => treeUri;

  Future<T?> _call<T>(String method, [Map<String, Object?> arguments = const {}]) =>
      _channel.invokeMethod<T>(method, {'treeUri': treeUri, ...arguments});

  @override
  Future<List<BackupEntry>> list(String dirID) async {
    final rows = await _call<List<Object?>>('list', {'id': dirID}) ?? const [];
    return [
      for (final row in rows.cast<Map<Object?, Object?>>())
        BackupEntry(
          id: row['id']! as String,
          name: row['name']! as String,
          isDirectory: row['isDirectory']! as bool,
          size: (row['size'] as num?)?.toInt() ?? 0,
          modified: (row['modified'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  @override
  Future<String> createDirectory(String parentID, String name) async =>
      (await _call<String>('createDirectory', {'parent': parentID, 'name': name}))!;

  @override
  Future<void> writeFile(String parentID, String name, String sourcePath, String? existingID) =>
      _call('writeFile', {'parent': parentID, 'name': name, 'source': sourcePath, 'existing': existingID});

  @override
  Future<void> readFile(String id, String destinationPath) =>
      _call('readFile', {'id': id, 'destination': destinationPath});

  @override
  Future<void> delete(String id) => _call('delete', {'id': id});

  @override
  Future<String> displayName() async => await _call<String>('displayName') ?? treeUri;
}
