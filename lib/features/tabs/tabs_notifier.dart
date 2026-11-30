import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/backup/backup_notifier.dart';
import '../../core/providers/global_providers.dart';
import '../../l10n/app_localizations.dart';

/// One tab of the app shell: a file manager showing [folder], or the document [docID] (opened
/// from [folder]; closing the document turns the tab back into that file manager).
@immutable
class AppTab {
  const AppTab({required this.id, required this.folder, this.docID, this.docPath});

  /// Unique per tab (never a list index).
  final int id;

  /// The file manager's folder (also while a document is shown, to go back to).
  final String folder;

  /// The open document, null for a file manager tab.
  final int? docID;

  /// Path of [docID]'s file.
  final String? docPath;

  bool get isDocument => docID != null;

  /// File name for a document, folder name for a file manager.
  String get title {
    if (docPath != null) return p.basenameWithoutExtension(docPath!);
    final name = p.basename(folder);
    return name.isEmpty ? folder : name;
  }

  AppTab withFolder(String folder) => AppTab(id: id, folder: folder, docID: docID, docPath: docPath);
  AppTab withDocument(int docID, String docPath) => AppTab(id: id, folder: folder, docID: docID, docPath: docPath);
  AppTab withoutDocument() => AppTab(id: id, folder: folder);
}

@immutable
class TabsState {
  const TabsState({required this.tabs, required this.activeID});

  /// In strip order; never empty.
  final List<AppTab> tabs;
  final int activeID;

  AppTab get active => tabs.firstWhere((t) => t.id == activeID);
  AppTab? byID(int id) => tabs.where((t) => t.id == id).firstOrNull;

  TabsState copyWith({List<AppTab>? tabs, int? activeID}) =>
      TabsState(tabs: List.unmodifiable(tabs ?? this.tabs), activeID: activeID ?? this.activeID);

  TabsState replace(AppTab tab) => copyWith(tabs: [for (final t in tabs) t.id == tab.id ? tab : t]);
}

/// The tabs of the app shell. Documents are opened and closed through [openDocumentsProvider];
/// this only tracks which tab shows which document. Documents opened elsewhere (the PDF import's
/// note) never show up here.
class TabsNotifier extends Notifier<TabsState> {
  int _nextID = 0;

  /// Tabs whose document is being closed (ignores a second close).
  final Set<int> _closing = {};

  @override
  TabsState build() {
    // The first tab starts where the file manager always started.
    final platform = ref.read(platformProvider);
    final folder = Platform.isAndroid ? platform.currentDirectory : p.join(platform.homeDirectory, 'frognotes');
    final tab = AppTab(id: _nextID++, folder: folder);
    return TabsState(tabs: List.unmodifiable([tab]), activeID: tab.id);
  }

  void activate(int tabID) {
    if (state.byID(tabID) == null || state.activeID == tabID) return;
    state = state.copyWith(activeID: tabID);
  }

  /// Adds a file manager tab in the last folder used and shows it.
  void addFileManagerTab() {
    final tab = AppTab(id: _nextID++, folder: ref.read(platformProvider).currentDirectory);
    final index = state.tabs.indexWhere((t) => t.id == state.activeID);
    state = state.copyWith(tabs: [...state.tabs]..insert(index + 1, tab), activeID: tab.id);
  }

  void setFolder(int tabID, String folder) {
    final tab = state.byID(tabID);
    if (tab == null || tab.folder == folder) return;
    state = state.replace(tab.withFolder(folder));
  }

  /// The tab showing the file at [path], if any.
  AppTab? tabWithFile(String path) {
    final canonical = p.canonicalize(path);
    return state.tabs.where((t) => t.docPath != null && p.canonicalize(t.docPath!) == canonical).firstOrNull;
  }

  /// Opens the `.bnf` file at [path] in file manager tab [tabID] and shows it. If the file is open
  /// in a tab already, that tab is shown instead. Returns false if the file doesn't exist; throws
  /// a `BnfFormatException` for invalid files.
  Future<bool> openDocument(int tabID, String path) async {
    final existing = tabWithFile(path);
    if (existing != null) {
      activate(existing.id);
      return true;
    }

    final docID = await ref.read(openDocumentsProvider.notifier).open(path);
    if (docID == null) return false;
    unawaited(ref.read(documentProvider(docID).notifier).loadWindowPages());    //pages load while the editor opens

    final tab = state.byID(tabID);
    if (tab == null || tab.isDocument) {
      // The tab was closed (or got another document) while the file was read.
      await ref.read(openDocumentsProvider.notifier).close(docID);
      return true;
    }
    state = state.replace(tab.withDocument(docID, path)).copyWith(activeID: tabID);
    print('tabs: tab $tabID shows doc $docID ($path)');
    return true;
  }

  /// Saves and closes the document of tab [tabID]; the tab shows its file manager again.
  Future<void> closeDocument(int tabID) async {
    final tab = state.byID(tabID);
    if (tab == null || !tab.isDocument || !_closing.add(tabID)) return;
    try {
      await ref.read(openDocumentsProvider.notifier).close(tab.docID!);
      ref.read(backupProvider.notifier).backUpAfterSave();     //closing saves (P6-07)
      await ref.read(editorSetupProvider.notifier).saveToJson();
    } finally {
      _closing.remove(tabID);
      final current = state.byID(tabID);
      if (current != null && current.docID == tab.docID) state = state.replace(current.withoutDocument());
    }
  }

  /// [closeDocument] for the tab showing [docID].
  Future<void> closeDocumentOf(int docID) async {
    final tab = state.tabs.where((t) => t.docID == docID).firstOrNull;
    if (tab != null) await closeDocument(tab.id);
  }

  /// Closes tab [tabID] (saving its document). The last tab is replaced by a file manager tab.
  Future<void> closeTab(int tabID) async {
    if (state.byID(tabID) == null) return;
    await closeDocument(tabID);
    final index = state.tabs.indexWhere((t) => t.id == tabID);
    if (index == -1) return;
    final tabs = [...state.tabs]..removeAt(index);
    if (tabs.isEmpty) tabs.add(AppTab(id: _nextID++, folder: state.tabs[index].folder));
    final activeID = state.activeID == tabID ? tabs[(index - 1).clamp(0, tabs.length - 1)].id : state.activeID;
    state = state.copyWith(tabs: tabs, activeID: activeID);
  }

  /// Paths of the documents open in tabs that are [paths] or inside one of them (folders).
  List<String> openFilesIn(Iterable<String> paths) {
    final roots = paths.map(p.canonicalize).toList();
    return [
      for (final tab in state.tabs)
        if (tab.docPath case final doc?)
          if (roots.any((root) => root == p.canonicalize(doc) || p.isWithin(root, p.canonicalize(doc)))) doc,
    ];
  }
}

final tabsProvider = NotifierProvider<TabsNotifier, TabsState>(TabsNotifier.new);

/// True (and shows a message) if one of [entities] is, or contains, a document open in a tab.
/// Renaming, moving or deleting it would pull the file away under the open document.
bool blockedByOpenTab(BuildContext context, WidgetRef ref, Iterable<FileSystemEntity> entities) {
  final open = ref.read(tabsProvider.notifier).openFilesIn(entities.map((e) => e.path));
  if (open.isEmpty) return false;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(AppLocalizations.of(context)!.file_open_in_tab(p.basename(open.first)))));
  return true;
}
