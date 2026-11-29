import 'dart:io';

import 'package:path/path.dart' as p;

import '../utils/file_export.dart' show freeName;
import 'backup_target.dart';

/// Backup of the notes folder to a folder the user picked (P6-07, decided with the project owner
/// 2026-11-29): the backup mirrors the notes folder, runs when the user saves, and can be
/// restored. The working files stay in app storage; nothing here touches saving or lazy loading.
///
/// Safety rules, because a mirror deletes things:
/// - The backup never goes into the picked folder itself but into its own subfolder
///   [backupFolderName], marked by a [backupMarkerName] file. A picked folder that has the marker
///   (the user picked the backup folder itself) is used directly. So picking e.g. `Documents`
///   never deletes anything else there.
/// - [mirrorToBackup] refuses to run if the marker is gone from the backup folder.
/// - [openBackupRoot] reports an existing backup, so the app can ask (restore / replace) before
///   the first mirror; a fresh install must never wipe the backup with its empty notes folder.

/// The subfolder created in the picked folder.
const backupFolderName = 'BetterNotes backup';

/// Marks a folder as a BetterNotes backup folder.
const backupMarkerName = '.betternotes-backup';

const _markerContent = 'This folder is a backup of the BetterNotes notes folder. BetterNotes keeps it '
    'identical to the notes folder: files deleted in the app are deleted here too.\n';

/// The backup folder found or created by [openBackupRoot].
class BackupRoot {
  const BackupRoot(this.id, {required this.hasBackup});

  final String id;

  /// The folder already contains a backup (anything besides the marker).
  final bool hasBackup;
}

class BackupException implements Exception {
  BackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

bool _isOwnFile(BackupEntry e) => e.name == backupMarkerName || e.name.endsWith(backupTempSuffix);

/// Finds the backup folder in the folder the user picked, creating it (with the marker) if needed.
Future<BackupRoot> openBackupRoot(BackupTarget target) async {
  final picked = await target.list(target.pickedId);
  if (picked.any((e) => e.name == backupMarkerName && !e.isDirectory)) {
    return BackupRoot(target.pickedId, hasBackup: picked.any((e) => !_isOwnFile(e)));
  }
  final existing = picked.where((e) => e.name == backupFolderName && e.isDirectory).firstOrNull;
  final rootID = existing?.id ?? await target.createDirectory(target.pickedId, backupFolderName);
  final content = existing == null ? const <BackupEntry>[] : await target.list(rootID);
  if (!content.any((e) => e.name == backupMarkerName)) await _writeMarker(target, rootID);
  return BackupRoot(rootID, hasBackup: content.any((e) => !_isOwnFile(e)));
}

Future<void> _writeMarker(BackupTarget target, String rootID) async {
  final temp = await Directory.systemTemp.createTemp('bn_marker');
  try {
    final file = File(p.join(temp.path, backupMarkerName));
    await file.writeAsString(_markerContent, flush: true);
    await target.writeFile(rootID, backupMarkerName, file.path, null);
  } finally {
    await temp.delete(recursive: true);
  }
}

/// What a backup or restore did.
class BackupResult {
  int copied = 0;
  int deleted = 0;
  int unchanged = 0;

  @override
  String toString() => 'copied $copied, deleted $deleted, unchanged $unchanged';
}

/// Makes the backup folder [rootID] identical to the local folder [localDir]: copies files that
/// are new, have another size or are newer than their backup copy, creates folders, and deletes
/// what is gone locally (and leftover temporary files). Symbolic links are skipped.
Future<BackupResult> mirrorToBackup(BackupTarget target, String rootID, String localDir) async {
  final rootEntries = await target.list(rootID);
  if (!rootEntries.any((e) => e.name == backupMarkerName && !e.isDirectory)) {
    throw BackupException('The backup folder is no longer marked as a BetterNotes backup; '
        'nothing was changed. Pick the backup folder again in the settings.');
  }
  final result = BackupResult();
  await _mirrorDirectory(target, rootID, Directory(localDir), result, rootEntries);
  return result;
}

Future<void> _mirrorDirectory(BackupTarget target, String dirID, Directory local, BackupResult result,
    [List<BackupEntry>? entries]) async {
  final remote = <String, BackupEntry>{};
  for (final e in entries ?? await target.list(dirID)) {
    if (e.name == backupMarkerName) continue;
    if (e.name.endsWith(backupTempSuffix)) {
      await target.delete(e.id);
      continue;
    }
    remote[e.name] = e;
  }

  final children = await local.list(followLinks: false).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final child in children) {
    final name = p.basename(child.path);
    if (name == backupMarkerName || name.endsWith(backupTempSuffix)) continue;
    var existing = remote.remove(name);
    if (child is Directory) {
      if (existing != null && !existing.isDirectory) {
        await target.delete(existing.id);
        existing = null;
      }
      final id = existing?.id ?? await target.createDirectory(dirID, name);
      await _mirrorDirectory(target, id, child, result);
    } else if (child is File) {
      if (existing != null && existing.isDirectory) {
        await target.delete(existing.id);
        existing = null;
      }
      final stat = await child.stat();
      if (existing != null &&
          existing.size == stat.size &&
          stat.modified.millisecondsSinceEpoch <= existing.modified) {
        result.unchanged++;
        continue;
      }
      await target.writeFile(dirID, name, child.path, existing?.id);
      result.copied++;
    }
  }

  for (final gone in remote.values) {
    await target.delete(gone.id);
    result.deleted++;
  }
}

/// Copies the backup folder [rootID] into the local folder [localDir]. Never overwrites a local
/// file: a file missing locally is copied, an identical one is skipped, and a different one comes
/// back next to it as `name (1).ext` (the import rule).
Future<BackupResult> restoreFromBackup(BackupTarget target, String rootID, String localDir) async {
  final result = BackupResult();
  await Directory(localDir).create(recursive: true);
  await _restoreDirectory(target, rootID, localDir, result);
  return result;
}

Future<void> _restoreDirectory(BackupTarget target, String dirID, String localDir, BackupResult result) async {
  final entries = (await target.list(dirID)).where((e) => !_isOwnFile(e)).toList()
    ..sort((a, b) => a.name.compareTo(b.name));
  for (final entry in entries) {
    final path = p.join(localDir, entry.name);
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (entry.isDirectory) {
      final dir = type == FileSystemEntityType.directory || type == FileSystemEntityType.notFound
          ? path
          : p.join(localDir, await freeName(localDir, entry.name));
      await Directory(dir).create();
      await _restoreDirectory(target, entry.id, dir, result);
      continue;
    }
    // Read into a temporary file first, so a failed copy never leaves a half file under the
    // note's name.
    final temp = '$path$backupTempSuffix';
    await target.readFile(entry.id, temp);
    if (type == FileSystemEntityType.notFound) {
      await File(temp).rename(path);
      result.copied++;
    } else if (type == FileSystemEntityType.file && await _sameContent(path, temp)) {
      await File(temp).delete();
      result.unchanged++;
    } else {
      await File(temp).rename(p.join(localDir, await freeName(localDir, entry.name)));
      result.copied++;
    }
  }
}

Future<bool> _sameContent(String a, String b) async {
  final fileA = File(a), fileB = File(b);
  if (await fileA.length() != await fileB.length()) return false;
  final rafA = await fileA.open(), rafB = await fileB.open();
  try {
    const chunk = 1 << 20;
    while (true) {
      final x = await rafA.read(chunk);
      final y = await rafB.read(chunk);
      if (x.length != y.length) return false;
      if (x.isEmpty) return true;
      for (var i = 0; i < x.length; i++) {
        if (x[i] != y[i]) return false;
      }
    }
  } finally {
    await rafA.close();
    await rafB.close();
  }
}
