import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/backup/backup_notifier.dart';
import '../../core/providers/global_providers.dart';
import '../../l10n/app_localizations.dart';

/// One tab of the app shell: a file manager showing [folder], or the document at [docPath] (opened
/// from [folder]; closing the document turns the tab back into that file manager).
///
/// A document tab is *loaded* ([docID] set) or *unloaded*: beyond the number of loaded document tabs
/// (setting, TB-03) the tab used longest ago is saved and closed but stays in the strip, and is
/// opened again (at its page and zoom) when it is shown.
@immutable
class AppTab {
  const AppTab({required this.id, required this.folder, this.docID, this.docPath});

  /// Unique per tab (never a list index).
  final int id;

  /// The file manager's folder (also while a document is shown, to go back to).
  final String folder;

  /// The open document; null for a file manager tab and for an unloaded document tab.
  final int? docID;

  /// The document's file; null for a file manager tab.
  final String? docPath;

  bool get isDocument => docPath != null;
  bool get isLoaded => docID != null;

  /// File name for a document, folder name for a file manager.
  String get title {
    if (docPath != null) return p.basenameWithoutExtension(docPath!);
    final name = p.basename(folder);
    return name.isEmpty ? folder : name;
  }

  AppTab withFolder(String folder) => AppTab(id: id, folder: folder, docID: docID, docPath: docPath);
  AppTab withDocument(int docID, String docPath) => AppTab(id: id, folder: folder, docID: docID, docPath: docPath);
  AppTab unloaded() => AppTab(id: id, folder: folder, docPath: docPath);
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

/// Where a document tab was (page and zoom/scroll), kept while it is unloaded.
class TabView {
  int? pageIndex;
  Matrix4? transform;
}

/// The tabs of the app shell. Documents are opened and closed through [openDocumentsProvider];
/// this only tracks which tab shows which document. Documents opened elsewhere (the PDF import's
/// note) never show up here.
class TabsNotifier extends Notifier<TabsState> {
  int _nextID = 0;

  /// Tabs whose document is being closed or unloaded (ignores a second close).
  final Set<int> _closing = {};

  /// Tabs whose document is being opened.
  final Set<int> _loading = {};

  /// Tab IDs, least recently used first.
  final List<int> _used = [];

  final Map<int, TabView> _views = {};

  @override
  TabsState build() {
    // The first tab starts where the file manager always started.
    final platform = ref.read(platformProvider);
    final folder = Platform.isAndroid ? platform.currentDirectory : p.join(platform.homeDirectory, 'frognotes');
    final tab = AppTab(id: _nextID++, folder: folder);
    _used.add(tab.id);
    ref.listen(settingsProvider.select((s) => s.loadedDocumentTabs), (_, _) => _enforceLimit());
    return TabsState(tabs: List.unmodifiable([tab]), activeID: tab.id);
  }

  void _touch(int tabID) => _used
    ..remove(tabID)
    ..add(tabID);

  /// Shows tab [tabID]; an unloaded document is opened again.
  void activate(int tabID) {
    final tab = state.byID(tabID);
    if (tab == null) return;
    _touch(tabID);
    if (state.activeID != tabID) state = state.copyWith(activeID: tabID);
    if (tab.isDocument && !tab.isLoaded) unawaited(_reload(tab));
    _enforceLimit();
  }

  /// Adds a file manager tab in the last folder used and shows it.
  void addFileManagerTab() {
    final tab = AppTab(id: _nextID++, folder: ref.read(platformProvider).currentDirectory);
    final index = state.tabs.indexWhere((t) => t.id == state.activeID);
    _touch(tab.id);
    state = state.copyWith(tabs: [...state.tabs]..insert(index + 1, tab), activeID: tab.id);
  }

  /// Moves tab [tabID] to [index] in the strip (index in the list without the moved tab).
  void moveTab(int tabID, int index) {
    final from = state.tabs.indexWhere((t) => t.id == tabID);
    if (from == -1) return;
    final tabs = [...state.tabs];
    final tab = tabs.removeAt(from);
    final to = index.clamp(0, tabs.length);
    if (to == from) return;
    tabs.insert(to, tab);
    state = state.copyWith(tabs: tabs);
  }

  void setFolder(int tabID, String folder) {
    final tab = state.byID(tabID);
    if (tab == null || tab.folder == folder) return;
    state = state.replace(tab.withFolder(folder));
  }

  /// The tab showing the file at [path] (loaded or not), if any.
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
    _views.remove(tabID);         //a new document starts at its beginning
    return _load(tabID, path);
  }

  /// Reopens unloaded document tab [tab] at its page. A file that is gone or can't be read turns
  /// the tab into its file manager, with a message.
  Future<void> _reload(AppTab tab) async {
    final path = tab.docPath!;
    Object? error;
    var found = false;
    try {
      found = await _load(tab.id, path);
    } catch (e) {
      error = e;
      print('tabs: reloading $path failed: $e');
    }
    if (found) return;
    if (_loading.contains(tab.id)) return;      //already being loaded
    final current = state.byID(tab.id);
    if (current != null && current.docPath == path && !current.isLoaded) {
      _views.remove(tab.id);
      state = state.replace(current.withoutDocument());
    }
    final context = scaffoldMessengerKey.currentContext;
    final text = context != null ? AppLocalizations.of(context) : null;
    final name = p.basename(path);
    scaffoldMessengerKey.currentState?.showSnackBar(SnackBar(content: Text(error == null
        ? text?.file_gone(name) ?? '"$name" was moved or deleted.'
        : text?.open_failed_message(error.toString()) ?? 'Could not open $name: $error')));
  }

  /// Opens [path] for tab [tabID] (a file manager tab, or the tab's own unloaded document).
  Future<bool> _load(int tabID, String path) async {
    if (!_loading.add(tabID)) return false;
    try {
      final docID = await ref.read(openDocumentsProvider.notifier).open(path);
      if (docID == null) return false;
      final notifier = ref.read(documentProvider(docID).notifier);
      final pageIndex = _views[tabID]?.pageIndex;
      if (pageIndex != null && pageIndex > 0 && pageIndex < ref.read(documentProvider(docID)).pageList.length) {
        unawaited(notifier.setCurrentPageIndex(pageIndex));      //loads the window around it
      } else {
        unawaited(notifier.loadWindowPages());                   //pages load while the editor opens
      }

      final tab = state.byID(tabID);
      if (tab == null || tab.isLoaded || (tab.docPath != null && tab.docPath != path)) {
        // The tab was closed (or got another document) while the file was read.
        await ref.read(openDocumentsProvider.notifier).close(docID);
        return true;
      }
      _touch(tabID);
      state = state.replace(tab.withDocument(docID, path)).copyWith(activeID: tabID);
      print('tabs: tab $tabID shows doc $docID ($path)');
      _enforceLimit();
      return true;
    } finally {
      _loading.remove(tabID);
    }
  }

  /// Unloads the least recently used document tabs beyond the setting (never the active one).
  void _enforceLimit() {
    final limit = ref.read(settingsProvider).loadedDocumentTabs;
    final loaded = [
      for (final id in _used)
        if (state.byID(id) case final tab? when tab.isLoaded && !_closing.contains(id)) tab,
    ];
    var excess = loaded.length - limit;
    for (final tab in loaded) {
      if (excess <= 0) break;
      if (tab.id == state.activeID) continue;
      unawaited(_unload(tab.id));
      excess--;
    }
  }

  /// Saves and closes the document of tab [tabID]; the tab stays and remembers where it was.
  Future<void> _unload(int tabID) async {
    final tab = state.byID(tabID);
    if (tab == null || !tab.isLoaded || !_closing.add(tabID)) return;
    final docID = tab.docID!;
    print('tabs: unloading tab $tabID (${tab.docPath})');
    // The editor goes away with this and leaves its zoom/scroll in the view (rememberTransform).
    (_views[tabID] ??= TabView()).pageIndex = ref.read(documentProvider(docID)).currentPageIndex;
    state = state.replace(tab.unloaded());
    try {
      await ref.read(openDocumentsProvider.notifier).close(docID);
      ref.read(backupProvider.notifier).backUpAfterSave();     //closing saves (P6-07)
    } finally {
      _closing.remove(tabID);
    }
  }

  /// Called by a tab's editor when it goes away: its zoom/scroll, used when the tab reloads.
  void rememberTransform(int tabID, Matrix4 transform) => (_views[tabID] ??= TabView()).transform = transform;

  /// The zoom/scroll to start tab [tabID]'s editor with (after a reload), once.
  Matrix4? takeTransform(int tabID) {
    final view = _views[tabID];
    final transform = view?.transform;
    view?.transform = null;
    return transform;
  }

  /// Saves and closes the document of tab [tabID]; the tab shows its file manager again.
  Future<void> closeDocument(int tabID) async {
    final tab = state.byID(tabID);
    if (tab == null || !tab.isDocument) return;
    if (!tab.isLoaded) {
      if (_closing.contains(tabID)) return;      //being unloaded; the file is saved by that
      _views.remove(tabID);
      state = state.replace(tab.withoutDocument());
      return;
    }
    if (!_closing.add(tabID)) return;
    try {
      await ref.read(openDocumentsProvider.notifier).close(tab.docID!);
      ref.read(backupProvider.notifier).backUpAfterSave();     //closing saves (P6-07)
      await ref.read(editorSetupProvider.notifier).saveToJson();
    } finally {
      _closing.remove(tabID);
      final current = state.byID(tabID);
      if (current != null && current.docID == tab.docID) state = state.replace(current.withoutDocument());
      // Set after the editor is gone: it leaves its zoom/scroll when disposed.
      WidgetsBinding.instance.addPostFrameCallback((_) => _views.remove(tabID));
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
    _used.remove(tabID);
    _views.remove(tabID);
    if (state.activeID == tabID) {
      state = state.copyWith(tabs: tabs);
      activate(tabs[(index - 1).clamp(0, tabs.length - 1)].id);
    } else {
      state = state.copyWith(tabs: tabs);
    }
  }

  /// Paths of the documents in tabs (loaded or not) that are [paths] or inside one of them (folders).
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
