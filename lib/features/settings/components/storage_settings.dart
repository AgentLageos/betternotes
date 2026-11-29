import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/backup/backup_notifier.dart';
import '../../../l10n/app_localizations.dart';

/// **Settings → Storage**: the backup folder (P6-07).
class StorageSettings extends ConsumerStatefulWidget {
  const StorageSettings({super.key});

  @override
  ConsumerState<StorageSettings> createState() => _StorageSettingsState();
}

class _StorageSettingsState extends ConsumerState<StorageSettings> {
  /// A pick, restore or backup started here is running.
  bool _busy = false;

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickFolder(AppLocalizations text) => _run(() async {
        final backup = ref.read(backupProvider.notifier);
        final PickedBackupFolder? picked;
        try {
          picked = await backup.pickFolder(dialogTitle: text.backup_folder);
        } catch (e) {
          _show(text.backup_failed(e.toString()));
          return;
        }
        if (picked == null) return;
        var restoreFirst = false;
        if (picked.hasBackup) {
          if (!mounted) return;
          final choice = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(text.backup_existing_title),
              content: Text(text.backup_existing_message),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context), child: Text(text.cancel)),
                TextButton(onPressed: () => Navigator.pop(context, false), child: Text(text.backup_existing_replace)),
                FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(text.backup_existing_restore)),
              ],
            ),
          );
          if (choice == null) {
            await backup.discardPicked(picked);
            return;
          }
          restoreFirst = choice;
        }
        final error = await backup.usePicked(picked, restoreFirst: restoreFirst);
        _show(error == null
            ? (restoreFirst ? text.backup_restore_done : text.backup_done)
            : text.backup_failed(error));
      });

  Future<bool> _confirm(String message, String action) async {
    final text = AppLocalizations.of(context)!;
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(message),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(text.cancel)),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context)!;
    final backup = ref.watch(backupProvider);
    final notifier = ref.read(backupProvider.notifier);
    final busy = _busy || backup.running;

    final String status;
    if (backup.running) {
      status = text.backup_running;
    } else if (backup.lastError != null) {
      status = text.backup_failed(backup.lastError!);
    } else if (backup.lastBackup != null) {
      final time = backup.lastBackup!;
      status = text.backup_last(
          '${MaterialLocalizations.of(context).formatMediumDate(time)} ${TimeOfDay.fromDateTime(time).format(context)}');
    } else {
      status = text.backup_never;
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(text.storage, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        Text(text.backup, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(text.backup_explanation),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(backup.enabled ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
              color: backup.enabled && backup.lastError == null ? null : Theme.of(context).colorScheme.error),
          title: Text(backup.enabled ? (backup.folderName ?? backup.folder!) : text.backup_no_folder),
          subtitle: backup.enabled ? Text(status) : null,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: busy ? null : () => _pickFolder(text),
              child: Text(backup.enabled ? text.backup_change_folder : text.backup_pick_folder),
            ),
            if (backup.enabled) ...[
              FilledButton.tonal(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                          final error = await notifier.backUp();
                          _show(error == null ? text.backup_done : text.backup_failed(error));
                        }),
                child: Text(text.backup_now),
              ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                          if (!await _confirm(text.backup_restore_confirm, text.backup_restore)) return;
                          final error = await notifier.restore();
                          _show(error == null ? text.backup_restore_done : text.backup_restore_failed(error));
                        }),
                child: Text(text.backup_restore),
              ),
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => _run(() async {
                          if (!await _confirm(text.backup_remove_confirm, text.backup_remove_folder)) return;
                          await notifier.removeFolder();
                        }),
                child: Text(text.backup_remove_folder),
              ),
            ],
          ],
        ),
        if (busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
      ],
    );
  }
}
