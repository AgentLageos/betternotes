import 'dart:io';

import 'package:betternotes/core/backup/backup_sync.dart';
import 'package:betternotes/core/backup/backup_target.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

// Backup of the notes folder (P6-07), on desktop folders. The sync logic is the same on Android;
// only the target operations differ (Storage Access Framework, Kotlin, checked on the device).
void main() {
  late Directory notes;
  late Directory picked;
  late DirectoryBackupTarget target;

  setUp(() async {
    notes = await Directory.systemTemp.createTemp('backup_notes');
    picked = await Directory.systemTemp.createTemp('backup_picked');
    target = DirectoryBackupTarget(picked.path);
  });
  tearDown(() async {
    await notes.delete(recursive: true);
    await picked.delete(recursive: true);
  });

  File write(String dir, String relative, String content) =>
      File(p.join(dir, relative))..createSync(recursive: true)..writeAsStringSync(content);

  String backupDir() => p.join(picked.path, backupFolderName);

  /// Relative path → content of every file under [dir] (marker left out).
  Map<String, String> tree(String dir) => {
        for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
          if (p.basename(f.path) != backupMarkerName) p.relative(f.path, from: dir): f.readAsStringSync(),
      };

  test('the backup goes into its own marked subfolder; other files in the picked folder stay', () async {
    write(picked.path, 'unrelated.txt', 'mine');
    write(notes.path, 'a.bnf', 'A');

    final root = await openBackupRoot(target);
    expect(root.id, backupDir());
    expect(root.hasBackup, isFalse);
    expect(File(p.join(backupDir(), backupMarkerName)).existsSync(), isTrue);

    await mirrorToBackup(target, root.id, notes.path);
    expect(File(p.join(picked.path, 'unrelated.txt')).readAsStringSync(), 'mine');
    expect(tree(backupDir()), {'a.bnf': 'A'});
  });

  test('picking the backup folder itself uses it directly and reports the backup', () async {
    write(notes.path, 'a.bnf', 'A');
    final first = await openBackupRoot(target);
    await mirrorToBackup(target, first.id, notes.path);

    final again = await openBackupRoot(DirectoryBackupTarget(backupDir()));
    expect(again.id, backupDir());
    expect(again.hasBackup, isTrue);
    // Picking the parent again finds the same folder.
    final parent = await openBackupRoot(target);
    expect(parent.id, backupDir());
    expect(parent.hasBackup, isTrue);
  });

  test('the backup mirrors the notes folder: new, changed, renamed, moved and deleted', () async {
    write(notes.path, 'a.bnf', 'A');
    write(notes.path, 'folder/b.bnf', 'B');
    write(notes.path, 'folder/sub/c.bnf', 'C');
    final root = await openBackupRoot(target);

    var result = await mirrorToBackup(target, root.id, notes.path);
    expect(result.copied, 3);
    expect(tree(backupDir()), {'a.bnf': 'A', 'folder/b.bnf': 'B', 'folder/sub/c.bnf': 'C'});

    result = await mirrorToBackup(target, root.id, notes.path);
    expect((result.copied, result.deleted, result.unchanged), (0, 0, 3));

    write(notes.path, 'a.bnf', 'A longer');                                        //changed size
    final b = File(p.join(notes.path, 'folder/b.bnf'))..writeAsStringSync('X');    //same size, newer
    b.setLastModifiedSync(DateTime.now().add(const Duration(minutes: 1)));
    File(p.join(notes.path, 'folder/sub/c.bnf')).renameSync(p.join(notes.path, 'c renamed.bnf'));
    Directory(p.join(notes.path, 'folder/sub')).deleteSync();
    write(notes.path, 'new/d.bnf', 'D');

    await mirrorToBackup(target, root.id, notes.path);
    expect(tree(backupDir()), {'a.bnf': 'A longer', 'folder/b.bnf': 'X', 'c renamed.bnf': 'C', 'new/d.bnf': 'D'});
    expect(Directory(p.join(backupDir(), 'folder/sub')).existsSync(), isFalse);
    expect(File(p.join(backupDir(), backupMarkerName)).existsSync(), isTrue);
  });

  test('a file replaced by a folder of the same name (and back) is mirrored', () async {
    write(notes.path, 'x', 'file');
    final root = await openBackupRoot(target);
    await mirrorToBackup(target, root.id, notes.path);
    File(p.join(notes.path, 'x')).deleteSync();
    write(notes.path, 'x/inner.bnf', 'I');
    await mirrorToBackup(target, root.id, notes.path);
    expect(tree(backupDir()), {'x/inner.bnf': 'I'});
    Directory(p.join(notes.path, 'x')).deleteSync(recursive: true);
    write(notes.path, 'x', 'file again');
    await mirrorToBackup(target, root.id, notes.path);
    expect(tree(backupDir()), {'x': 'file again'});
  });

  test('leftover temporary files are deleted by the next backup and skipped by restore', () async {
    write(notes.path, 'a.bnf', 'A');
    final root = await openBackupRoot(target);
    write(backupDir(), 'a.bnf$backupTempSuffix', 'half');
    write(backupDir(), 'folder/b.bnf$backupTempSuffix', 'half');

    final restoredInto = await Directory.systemTemp.createTemp('backup_restore');
    addTearDown(() => restoredInto.delete(recursive: true));
    await restoreFromBackup(target, root.id, restoredInto.path);
    expect(tree(restoredInto.path), {});

    await mirrorToBackup(target, root.id, notes.path);
    expect(tree(backupDir()), {'a.bnf': 'A'});
  });

  test('the backup refuses to run when the marker is gone, and changes nothing', () async {
    write(notes.path, 'a.bnf', 'A');
    final root = await openBackupRoot(target);
    File(p.join(backupDir(), backupMarkerName)).deleteSync();
    write(backupDir(), 'other.txt', 'keep');

    await expectLater(mirrorToBackup(target, root.id, notes.path), throwsA(isA<BackupException>()));
    expect(tree(backupDir()), {'other.txt': 'keep'});
  });

  test('restore copies missing notes and never overwrites local ones', () async {
    write(notes.path, 'same.bnf', 'S');
    write(notes.path, 'differs.bnf', 'backup version');
    write(notes.path, 'folder/only in backup.bnf', 'O');
    final root = await openBackupRoot(target);
    await mirrorToBackup(target, root.id, notes.path);

    // The local folder changes afterwards (or is a fresh install).
    final local = await Directory.systemTemp.createTemp('backup_local');
    addTearDown(() => local.delete(recursive: true));
    write(local.path, 'same.bnf', 'S');
    write(local.path, 'differs.bnf', 'local version');
    write(local.path, 'local only.bnf', 'L');

    final result = await restoreFromBackup(target, root.id, local.path);
    expect(tree(local.path), {
      'same.bnf': 'S',
      'differs.bnf': 'local version',
      'differs (1).bnf': 'backup version',
      'folder/only in backup.bnf': 'O',
      'local only.bnf': 'L',
    });
    expect((result.copied, result.unchanged), (2, 1));
  });

  test('reinstall: restoring first, then backing up, keeps every note in the backup', () async {
    write(notes.path, 'a.bnf', 'A');
    write(notes.path, 'folder/b.bnf', 'B');
    final first = await openBackupRoot(target);
    await mirrorToBackup(target, first.id, notes.path);

    // Fresh install: empty notes folder; the user picks the same folder again.
    final fresh = await Directory.systemTemp.createTemp('backup_fresh');
    addTearDown(() => fresh.delete(recursive: true));
    final root = await openBackupRoot(target);
    expect(root.hasBackup, isTrue, reason: 'the app asks before the first backup');

    await restoreFromBackup(target, root.id, fresh.path);
    write(fresh.path, 'new.bnf', 'N');
    await mirrorToBackup(target, root.id, fresh.path);
    expect(tree(backupDir()), {'a.bnf': 'A', 'folder/b.bnf': 'B', 'new.bnf': 'N'});
    expect(tree(fresh.path), tree(backupDir()));
  });
}
