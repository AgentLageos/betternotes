import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_localizations.dart';
import '../providers/global_providers.dart';
import 'backup_sync.dart';
import 'backup_target.dart';

/// Shows messages that outlive the screen that caused them (a backup failing after the editor
/// was closed). Set as `MaterialApp.scaffoldMessengerKey`.
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

/// Backup settings and status (P6-07). Stored in SharedPreferences, so they don't depend on the
/// notes folder (P6-01).
class BackupState {
  const BackupState({this.folder, this.rootID, this.folderName, this.lastBackup, this.lastError, this.running = false});

  /// The folder the user picked: a `content://` tree URI on Android, a path elsewhere. Null: no
  /// backup.
  final String? folder;

  /// The backup folder inside it (`BetterNotes backup`, see `backup_sync.dart`).
  final String? rootID;
  final String? folderName;
  final DateTime? lastBackup;

  /// The error of the last backup, null if it worked.
  final String? lastError;
  final bool running;

  bool get enabled => folder != null && rootID != null;

  BackupState copyWith({DateTime? lastBackup, String? Function()? lastError, bool? running}) => BackupState(
        folder: folder,
        rootID: rootID,
        folderName: folderName,
        lastBackup: lastBackup ?? this.lastBackup,
        lastError: lastError != null ? lastError() : this.lastError,
        running: running ?? this.running,
      );
}

/// A folder the user just picked, not yet used for backups (see [BackupNotifier.pickFolder]).
class PickedBackupFolder {
  PickedBackupFolder._(this.target, this.root, this.name);

  final BackupTarget target;
  final BackupRoot root;
  final String name;

  /// The folder already holds a backup: ask before replacing it.
  bool get hasBackup => root.hasBackup;
}

class BackupNotifier extends Notifier<BackupState> {
  static const _keyFolder = 'backupFolder';
  static const _keyRoot = 'backupRoot';
  static const _keyName = 'backupFolderName';
  static const _keyLast = 'backupLast';
  static const _keyError = 'backupError';

  /// The running backup; a backup requested meanwhile runs once after it.
  Future<void>? _running;
  bool _again = false;

  /// Completes once the stored settings are in [state].
  late Future<void> loaded;

  @override
  BackupState build() {
    loaded = _load();
    return const BackupState();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_keyLast);
    state = BackupState(
      folder: prefs.getString(_keyFolder),
      rootID: prefs.getString(_keyRoot),
      folderName: prefs.getString(_keyName),
      lastBackup: last != null ? DateTime.tryParse(last) : null,
      lastError: prefs.getString(_keyError),
    );
  }

  String get notesFolder => p.join(ref.read(platformProvider).homeDirectory, 'betternotes');

  static BackupTarget _target(String folder) =>
      folder.startsWith('content://') ? SafBackupTarget(folder) : DirectoryBackupTarget(folder);

  /// Lets the user pick a folder and finds or creates the backup folder in it. Returns null if
  /// the user cancelled. Nothing is copied yet: call [usePicked] (or [discardPicked]).
  Future<PickedBackupFolder?> pickFolder({String? dialogTitle}) async {
    final uri = await FilePicker.pickDirectory(dialogTitle: dialogTitle);
    if (uri == null) return null;
    final folder = uri.scheme == 'content' ? uri.toString() : p.normalize(uri.toFilePath());
    final target = _target(folder);
    if (target is SafBackupTarget) await SafBackupTarget.persistPermission(folder);
    try {
      final root = await openBackupRoot(target);
      return PickedBackupFolder._(target, root, await target.displayName());
    } catch (_) {
      await _release(folder);
      rethrow;
    }
  }

  Future<void> discardPicked(PickedBackupFolder picked) async {
    if (picked.target.pickedId != state.folder) await _release(picked.target.pickedId);
  }

  /// Uses [picked] for backups from now on. With [restoreFirst] the backup in it is first
  /// restored into the notes folder (never overwriting, see [restoreFromBackup]); otherwise
  /// it is replaced by the notes folder. Then backs up once. Returns the backup's error, or null.
  Future<String?> usePicked(PickedBackupFolder picked, {required bool restoreFirst}) async {
    await loaded;
    final old = state.folder;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFolder, picked.target.pickedId);
    await prefs.setString(_keyRoot, picked.root.id);
    await prefs.setString(_keyName, picked.name);
    await prefs.remove(_keyLast);
    await prefs.remove(_keyError);
    state = BackupState(folder: picked.target.pickedId, rootID: picked.root.id, folderName: picked.name);
    if (old != null && old != picked.target.pickedId) await _release(old);
    if (restoreFirst) {
      final error = await restore();
      if (error != null) return error;
    }
    return backUp();
  }

  /// Stops backing up (the backup folder and its files stay).
  Future<void> removeFolder() async {
    await loaded;
    final old = state.folder;
    final prefs = await SharedPreferences.getInstance();
    for (final key in [_keyFolder, _keyRoot, _keyName, _keyLast, _keyError]) {
      await prefs.remove(key);
    }
    state = const BackupState();
    if (old != null) await _release(old);
  }

  Future<void> _release(String folder) async {
    try {
      if (folder.startsWith('content://')) await SafBackupTarget.releasePermission(folder);
    } catch (e) {
      print('backup: releasing $folder failed: $e');
    }
  }

  /// Mirrors the notes folder into the backup folder, if one is set. Runs while no open document
  /// is written. Returns the error, or null (also when no backup folder is set).
  Future<String?> backUp() async {
    await loaded;
    if (!state.enabled) return null;
    if (_running != null) {
      _again = true;
      await _running;
      return state.lastError;
    }
    final run = _backUpLoop();
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
    return state.lastError;
  }

  Future<void> _backUpLoop() async {
    do {
      _again = false;
      await _backUpOnce();
    } while (_again && state.enabled);
  }

  Future<void> _backUpOnce() async {
    final folder = state.folder, rootID = state.rootID;
    if (folder == null || rootID == null) return;
    state = state.copyWith(running: true);
    String? error;
    try {
      final result = await ref.read(openDocumentsProvider.notifier).whileFilesIdle(
            () => mirrorToBackup(_target(folder), rootID, notesFolder),
          );
      print('backup: $result');
    } catch (e) {
      error = e is BackupException ? e.message : e.toString();
      print('backup: failed: $error');
    }
    if (!ref.mounted || state.folder != folder) return;
    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    if (error == null) {
      await prefs.setString(_keyLast, now.toIso8601String());
      await prefs.remove(_keyError);
    } else {
      await prefs.setString(_keyError, error);
    }
    state = state.copyWith(lastBackup: error == null ? now : null, lastError: () => error, running: false);
  }

  /// Called after the user saved (save button, closing a document). Backs up in the background
  /// and shows a message if that fails; never blocks or fails the save.
  void backUpAfterSave() {
    unawaited(backUp().then((error) {
      if (error == null) return;
      final context = scaffoldMessengerKey.currentContext;
      final text = context != null ? AppLocalizations.of(context) : null;
      scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(text?.backup_failed(error) ?? 'Backup failed: $error')),
      );
    }));
  }

  /// Copies the backup into the notes folder (never overwriting local files). Returns the
  /// error, or null.
  Future<String?> restore() async {
    await loaded;
    final folder = state.folder, rootID = state.rootID;
    if (folder == null || rootID == null) return null;
    try {
      final result = await restoreFromBackup(_target(folder), rootID, notesFolder);
      print('backup: restore: $result');
      return null;
    } catch (e) {
      print('backup: restore failed: $e');
      return e is BackupException ? e.message : e.toString();
    }
  }
}

final backupProvider = NotifierProvider<BackupNotifier, BackupState>(BackupNotifier.new);
