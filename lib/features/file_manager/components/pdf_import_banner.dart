import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../providers/pdf_import_notifier.dart';

/// Strip below the file manager's top bar for a running or just finished PDF import: progress
/// with page count and a hint to keep the app open; afterwards "imported" (hides itself) or the
/// error (until closed). Empty when no import is shown.
class PdfImportBanner extends ConsumerWidget {
  const PdfImportBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final import = ref.watch(pdfImportProvider);
    if (import == null) return const SizedBox.shrink();

    final text = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final failed = import.error != null;
    final background = failed ? colors.errorContainer : colors.primaryContainer;
    final foreground = failed ? colors.onErrorContainer : colors.onPrimaryContainer;

    final String message;
    if (failed) {
      message = text.import_pdf_failed(import.error.toString());
    } else if (import.finished) {
      message = text.pdf_import_done(import.name);
    } else if (import.total == 0) {
      message = text.pdf_import_opening(import.name);
    } else {
      message = text.pdf_import_progress(import.name, import.done, import.total);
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
                child: LinearProgressIndicator(
                  value: import.total == 0 ? null : import.done / import.total,
                ),
              ),
            ],
          ],
        ),
      ),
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
