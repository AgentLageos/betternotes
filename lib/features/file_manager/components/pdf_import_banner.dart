import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../providers/pdf_import_notifier.dart';

/// Strip below the file manager's top bar for a running or just finished PDF import: progress and
/// a hint to keep the app open; a button for the password of a protected PDF; afterwards "imported"
/// (hides itself) or the error (until closed). Empty when no import is shown.
class PdfImportBanner extends ConsumerWidget {
  const PdfImportBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final import = ref.watch(pdfImportProvider);
    if (import == null) return const SizedBox.shrink();

    final text = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final failed = import.error != null || import.wrongPassword;
    final background = failed ? colors.errorContainer : colors.primaryContainer;
    final foreground = failed ? colors.onErrorContainer : colors.onPrimaryContainer;

    final String message;
    if (import.error is PdfUnsupportedException) {
      message = text.pdf_unsupported;
    } else if (import.error != null) {
      message = text.import_pdf_failed(import.error.toString());
    } else if (import.needsPassword) {
      message = import.wrongPassword ? text.pdf_password_wrong(import.name) : text.pdf_password_needed(import.name);
    } else if (import.finished) {
      message = text.pdf_import_done(import.name);
    } else if (import.total > 0) {
      message = text.pdf_importing_pages(import.name, import.done, import.total);
    } else {
      message = text.pdf_importing(import.name);
    }

    return Material(
      color: background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(failed ? Icons.error_outline : import.finished ? Icons.check : Icons.picture_as_pdf,
                    color: foreground, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(message, style: TextStyle(color: foreground))),
                if (import.needsPassword)
                  TextButton(
                    onPressed: () => _askPassword(context, ref, import.name),
                    child: Text(text.pdf_password_enter, style: TextStyle(color: foreground)),
                  ),
                if (!import.running)
                  IconButton(
                    icon: Icon(Icons.close, color: foreground),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => ref.read(pdfImportProvider.notifier).dismiss(),
                  )
                else
                  const SizedBox(width: 12),
              ],
            ),
            if (import.running) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: LinearProgressIndicator(value: import.total > 0 ? import.done / import.total : null),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Asks for the password of the PDF being imported and continues the import with it.
Future<void> _askPassword(BuildContext context, WidgetRef ref, String name) async {
  final password = await showDialog<String>(context: context, builder: (context) => _PasswordDialog(name: name));
  if (password != null) ref.read(pdfImportProvider.notifier).retry(password);
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.name});

  final String name;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(widget.name),
      content: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: true,
        decoration: InputDecoration(labelText: text.pdf_password),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(text.cancel)),
        TextButton(onPressed: () => Navigator.of(context).pop(_controller.text), child: Text(text.ok)),
      ],
    );
  }
}

/// True (and a message is shown) if a PDF import is running; used to block opening notes and
/// file operations meanwhile.
bool blockedByPdfImport(BuildContext context, WidgetRef ref) {
  if (!ref.read(pdfImportProvider.notifier).running) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.pdf_import_wait)));
  return true;
}
