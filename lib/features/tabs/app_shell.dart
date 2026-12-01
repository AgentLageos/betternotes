import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../editor/editor_screen.dart';
import '../file_manager/components/pdf_import_banner.dart';
import '../file_manager/file_manager_screen.dart';
import '../file_manager/providers/pdf_import_notifier.dart';
import 'tabs_notifier.dart';

/// Start screen: the tab strip and, below it, the active tab (a file manager or an editor).
///
/// Every tab stays built so it keeps its state (folder, selection, zoom and scroll); inactive
/// tabs are offstage (not painted, no input) with tickers off.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(tabsProvider);
    final active = tabs.active;
    final importRunning = ref.watch(pdfImportProvider.select((i) => i?.running ?? false));

    return PopScope(
      // System back: an editor goes back to its file manager; in a file manager it leaves the
      // app as before, unless a PDF import runs (closing the app would stop it).
      canPop: !active.isDocument && !importRunning,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (active.isDocument) {
          ref.read(tabsProvider.notifier).closeDocument(active.id);
        } else {
          blockedByPdfImport(context, ref);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const TabStrip(),
          Expanded(
            // The strip covers the status bar; the screens below must not pad for it again.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (final tab in tabs.tabs)
                    Offstage(
                      key: ValueKey(tab.id),
                      offstage: tab.id != active.id,
                      child: TickerMode(
                        enabled: tab.id == active.id,
                        child: tab.isLoaded
                            ? Editor(key: ValueKey(('doc', tab.docID)), docID: tab.docID!, tabID: tab.id)
                            : tab.isDocument
                                // unloaded (TB-03): opened again when shown
                                ? const Scaffold(body: Center(child: CircularProgressIndicator()))
                                : FileManager(key: const ValueKey('files'), tabID: tab.id),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The row of tabs above every screen, with a "+" for a new file manager tab.
class TabStrip extends ConsumerWidget {
  const TabStrip({super.key});

  static const double height = 30;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tabs = ref.watch(tabsProvider);
    final scheme = Theme.of(context).colorScheme;
    // A slightly shifted shade of the primary color, so the active tab (primary) stands out a
    // little and merges into the screen's top bar below it.
    final stripColor = Color.alphaBlend(
      scheme.primary.computeLuminance() < 0.1
          ? Colors.white.withValues(alpha: 0.10)
          : Colors.black.withValues(alpha: 0.12),
      scheme.primary,
    );
    final stripIsDark = stripColor.computeLuminance() < 0.4;
    final inactiveColor = stripIsDark ? Colors.white70 : Colors.black54;
    // A lone file manager tab has nothing to close (it would come back empty).
    final canCloseLast = tabs.tabs.length > 1 || tabs.tabs.single.isDocument;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: stripIsDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Material(
        color: stripColor,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: height,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const SizedBox(width: 8),
                  for (final tab in tabs.tabs)
                    _TabChip(
                      key: ValueKey(tab.id),
                      tab: tab,
                      active: tab.id == tabs.activeID,
                      closable: canCloseLast,
                      activeColor: scheme.primary,
                      activeTextColor: scheme.onPrimary,
                      inactiveTextColor: inactiveColor,
                    ),
                  IconButton(
                    tooltip: AppLocalizations.of(context)!.new_tab,
                    onPressed: () => ref.read(tabsProvider.notifier).addFileManagerTab(),
                    icon: Icon(Icons.add, size: 20, color: inactiveColor),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(width: 36, height: height),
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabChip extends ConsumerWidget {
  const _TabChip({
    super.key,
    required this.tab,
    required this.active,
    required this.closable,
    required this.activeColor,
    required this.activeTextColor,
    required this.inactiveTextColor,
  });

  final AppTab tab;
  final bool active;
  final bool closable;
  final Color activeColor;
  final Color activeTextColor;
  final Color inactiveTextColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = active ? activeTextColor : inactiveTextColor;
    if (active) {
      // Keep the active tab visible when the strip scrolls (narrow screens, many tabs).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context, duration: const Duration(milliseconds: 150));
      });
    }
    const radius = BorderRadius.vertical(top: Radius.circular(8));

    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Material(
        color: active ? activeColor : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => ref.read(tabsProvider.notifier).activate(tab.id),
          child: SizedBox(
            height: TabStrip.height - 4,
            child: Padding(
              padding: EdgeInsets.only(left: 10, right: closable ? 2 : 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(tab.isDocument ? Icons.description_outlined : Icons.folder_outlined, size: 16, color: color),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      tab.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: color, fontSize: 14),
                    ),
                  ),
                  if (closable)
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.close_tab,
                      onPressed: () => ref.read(tabsProvider.notifier).closeTab(tab.id),
                      icon: Icon(Icons.close, size: 16, color: color),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 26, height: 26),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
