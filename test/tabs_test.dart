import 'dart:io';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/document_view.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:frognotes/features/settings/providers/settings_notifier.dart';
import 'package:frognotes/features/tabs/app_shell.dart';
import 'package:frognotes/features/tabs/tabs_notifier.dart';
import 'package:frognotes/l10n/app_localizations.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings(loadedDocumentTabs: 2);

  void setLimit(int value) => state = state.copyWith(loadedDocumentTabs: value);
}

class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup()];

  @override
  Future<void> saveToJson() async {}
}

/// Tabs: each tab is a file manager or one open document (tabs_notifier.dart).
void main() {
  late Directory home;
  late String notes;
  late ProviderContainer container;

  TabsState tabs() => container.read(tabsProvider);
  TabsNotifier notifier() => container.read(tabsProvider.notifier);

  Future<String> createNote(String name, {int pages = 1}) async {
    final list = [for (var i = 0; i < pages; i++) PageModel(pageWidth: 100, pageHeight: 150)];
    final path = p.join(notes, '$name.bnf');
    await (await createDocumentFile(path, DocumentModel(
      pages: list,
      created: DateTime(2026),
      author: 'a',
      title: 't',
      pageList: [for (final page in list) page.pageID],
      pageHeights: [for (final page in list) page.pageHeight],
      pageWidths: [for (final page in list) page.pageWidth],
    ))).close();
    return path;
  }

  /// Waits (real time) until [done].
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    home = await Directory.systemTemp.createTemp('tabs_test');
    notes = p.join(home.path, 'frognotes');
    await Directory(p.join(notes, 'sub')).create(recursive: true);
    container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(home.path, p.join(notes, 'sub'))),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
      settingsProvider.overrideWith(_TestSettings.new),
    ]);
    container.read(meshRendererEnabledProvider.notifier).set(false);
  });

  tearDown(() async {
    for (final docID in [...container.read(openDocumentsProvider)]) {
      await container.read(openDocumentsProvider.notifier).close(docID);
    }
    container.dispose();
    await home.delete(recursive: true);
  });

  testWidgets('starts with one file manager tab; new tabs start in the last folder used', (tester) async {
    expect(tabs().tabs, hasLength(1));
    expect(tabs().active.isDocument, isFalse);
    if (!Platform.isAndroid) expect(tabs().active.folder, notes);

    final first = tabs().activeID;
    notifier().addFileManagerTab();
    expect(tabs().tabs, hasLength(2));
    expect(tabs().activeID, isNot(first));
    expect(tabs().active.folder, p.join(notes, 'sub'));
    expect(tabs().active.title, 'sub');

    notifier().setFolder(tabs().activeID, notes);
    expect(tabs().active.folder, notes);
    expect(tabs().byID(first)!.folder, notes);
  });

  testWidgets('moving tabs keeps the active tab and every tab', (tester) async {
    final a = tabs().activeID;
    notifier().addFileManagerTab();
    final b = tabs().activeID;
    notifier().addFileManagerTab();
    final c = tabs().activeID;
    expect(tabs().tabs.map((t) => t.id), [a, b, c]);

    notifier().moveTab(c, 0);
    expect(tabs().tabs.map((t) => t.id), [c, a, b]);
    notifier().moveTab(c, 2);
    expect(tabs().tabs.map((t) => t.id), [a, b, c]);
    notifier().moveTab(a, 99);                                   //clamped to the end
    expect(tabs().tabs.map((t) => t.id), [b, c, a]);
    notifier().moveTab(1234, 0);                                 //unknown tab: nothing happens
    expect(tabs().tabs.map((t) => t.id), [b, c, a]);
    expect(tabs().activeID, c);
  });

  testWidgets('a long press drags a tab to another place in the strip', (tester) async {
    final a = tabs().activeID;
    notifier().setFolder(a, p.join(notes, 'aaa'));
    notifier().addFileManagerTab();
    final b = tabs().activeID;
    notifier().setFolder(b, p.join(notes, 'bbb'));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: TabStrip()),
      ),
    ));

    final from = tester.getCenter(find.text('aaa'));
    final to = tester.getCenter(find.text('bbb'));
    final gesture = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 1; i <= 10; i++) {
      await gesture.moveTo(Offset.lerp(from, to + const Offset(40, 0), i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tabs().tabs.map((t) => t.id), [b, a]);
    expect(tabs().activeID, b, reason: 'dragging does not switch tabs');
  });

  testWidgets('opening a note turns the tab into it; the same note opens only once', (tester) async {
    await tester.runAsync(() async {
      final path = await createNote('first');
      final firstTab = tabs().activeID;

      expect(await notifier().openDocument(firstTab, path), isTrue);
      final docID = tabs().active.docID;
      expect(docID, isNotNull);
      expect(tabs().active.id, firstTab);
      expect(tabs().active.title, 'first');
      expect(container.read(openDocumentsProvider), [docID]);

      // From another tab: switches to the tab that has it, the new tab stays a file manager.
      notifier().addFileManagerTab();
      final secondTab = tabs().activeID;
      expect(await notifier().openDocument(secondTab, path), isTrue);
      expect(tabs().activeID, firstTab);
      expect(tabs().byID(secondTab)!.isDocument, isFalse);
      expect(container.read(openDocumentsProvider), [docID]);

      expect(await notifier().openDocument(secondTab, p.join(notes, 'missing.bnf')), isFalse);
      expect(tabs().byID(secondTab)!.isDocument, isFalse);
    });
  });

  testWidgets('closing the document shows the file manager again in its folder', (tester) async {
    await tester.runAsync(() async {
      final path = await createNote('first');
      final tab = tabs().activeID;
      final folder = tabs().active.folder;
      await notifier().openDocument(tab, path);

      await notifier().closeDocumentOf(tabs().active.docID!);
      expect(tabs().tabs, hasLength(1));
      expect(tabs().active.id, tab);
      expect(tabs().active.isDocument, isFalse);
      expect(tabs().active.folder, folder);
      expect(container.read(openDocumentsProvider), isEmpty);
    });
  });

  testWidgets('a document reopens at the page and view it was closed at', (tester) async {
    await tester.runAsync(() async {
      final path = await createNote('first', pages: 8);
      final tab = tabs().activeID;
      await notifier().openDocument(tab, path);
      final docID = tabs().active.docID!;
      final doc = container.read(documentProvider(docID).notifier);
      expect(doc.view, isNull, reason: 'a new document has no stored view');
      await doc.setCurrentPageIndex(5);
      doc.view = const DocumentView(zoom: 2.5, x: -12, y: 900);
      await notifier().closeDocumentOf(docID);

      await notifier().openDocument(tab, path);
      final reopened = container.read(documentProvider(tabs().active.docID!));
      expect(reopened.currentPageIndex, 5);
      expect(reopened.pages.map((page) => page.pageID), reopened.pageList.sublist(4, 7), reason: 'the window around page 5');
      expect(reopened.pages.map((page) => page.isTemp), [true, false, true], reason: 'only page 5 is read when opening');
      await until(() => container.read(documentProvider(tabs().active.docID!)).pages.every((page) => !page.isTemp));
      expect(reopened.placeholderHeight, reopened.pageTop(4));
      expect(container.read(documentProvider(tabs().active.docID!).notifier).view,
          const DocumentView(zoom: 2.5, x: -12, y: 900));
    });
  });

  testWidgets('closing tabs: the active one hands over to its neighbour, the last one is replaced', (tester) async {
    await tester.runAsync(() async {
      final path = await createNote('first');
      final a = tabs().activeID;
      notifier().addFileManagerTab();
      final b = tabs().activeID;
      notifier().addFileManagerTab();
      final c = tabs().activeID;
      await notifier().openDocument(c, path);

      await notifier().closeTab(c);
      expect(container.read(openDocumentsProvider), isEmpty);       //closing a tab closes its document
      expect(tabs().tabs.map((t) => t.id), [a, b]);
      expect(tabs().activeID, b);

      notifier().activate(a);
      await notifier().closeTab(b);                                 //not the active one
      expect(tabs().activeID, a);

      await notifier().closeTab(a);
      expect(tabs().tabs, hasLength(1));
      expect(tabs().activeID, isNot(a));
      expect(tabs().active.isDocument, isFalse);
    });
  });

  testWidgets('files open in a tab are found by their path and by every folder above them', (tester) async {
    await tester.runAsync(() async {
      final path = await createNote('first');
      await notifier().openDocument(tabs().activeID, path);

      expect(notifier().openFilesIn([path]), [path]);
      expect(notifier().openFilesIn([notes]), [path]);
      expect(notifier().openFilesIn([home.path]), [path]);
      expect(notifier().openFilesIn([p.join(notes, 'sub')]), isEmpty);
      expect(notifier().openFilesIn([p.join(notes, 'first.bnf2')]), isEmpty);
      expect(notifier().openFilesIn([p.join(notes, 'fir')]), isEmpty);
    });
  });

  group('loaded document tabs (setting: 2 in these tests)', () {
    /// Opens [path] in a new tab and returns the tab's ID.
    Future<int> openInNewTab(String path) async {
      notifier().addFileManagerTab();
      final tab = tabs().activeID;
      await notifier().openDocument(tab, path);
      return tab;
    }

    testWidgets('the tab used longest ago is unloaded and reloads at its page when shown', (tester) async {
      await tester.runAsync(() async {
        final a = await openInNewTab(await createNote('a', pages: 6));
        final docA = tabs().byID(a)!.docID!;
        await container.read(documentProvider(docA).notifier).setCurrentPageIndex(4);
        final b = await openInNewTab(await createNote('b'));
        expect(container.read(openDocumentsProvider), hasLength(2));

        final c = await openInNewTab(await createNote('c'));
        await until(() => container.read(openDocumentsProvider).length == 2);
        expect(tabs().byID(a)!.isLoaded, isFalse, reason: 'a was used longest ago');
        expect(tabs().byID(a)!.isDocument, isTrue, reason: 'the tab stays');
        expect(tabs().byID(a)!.title, 'a');
        expect(tabs().byID(b)!.isLoaded && tabs().byID(c)!.isLoaded, isTrue);
        expect(container.read(openDocumentsProvider), hasLength(2));

        notifier().activate(a);
        await until(() => tabs().byID(a)!.isLoaded && container.read(openDocumentsProvider).length == 2);
        expect(tabs().activeID, a);
        expect(container.read(documentProvider(tabs().byID(a)!.docID!)).currentPageIndex, 4);
        expect(tabs().byID(b)!.isLoaded, isFalse, reason: 'now b was used longest ago');
        expect(tabs().byID(c)!.isLoaded, isTrue);
      });
    });

    testWidgets('lowering the setting unloads; never the active tab', (tester) async {
      await tester.runAsync(() async {
        final a = await openInNewTab(await createNote('a'));
        final b = await openInNewTab(await createNote('b'));
        (container.read(settingsProvider.notifier) as _TestSettings).setLimit(1);
        await until(() => container.read(openDocumentsProvider).length == 1);
        expect(tabs().byID(a)!.isLoaded, isFalse);
        expect(tabs().byID(b)!.isLoaded, isTrue);
        expect(tabs().activeID, b);
      });
    });

    testWidgets('an unloaded tab whose file is gone turns into its file manager', (tester) async {
      await tester.runAsync(() async {
        final pathA = await createNote('a');
        final a = await openInNewTab(pathA);
        final folder = tabs().byID(a)!.folder;
        await openInNewTab(await createNote('b'));
        await openInNewTab(await createNote('c'));
        await until(() => !tabs().byID(a)!.isLoaded);
        await until(() => container.read(openDocumentsProvider).length == 2);
        await File(pathA).delete();

        notifier().activate(a);
        await until(() => !tabs().byID(a)!.isDocument);
        expect(tabs().byID(a)!.isDocument, isFalse);
        expect(tabs().byID(a)!.folder, folder);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('closing an unloaded tab, and opening its file again from a file manager', (tester) async {
      await tester.runAsync(() async {
        final pathA = await createNote('a');
        final a = await openInNewTab(pathA);
        await openInNewTab(await createNote('b'));
        await openInNewTab(await createNote('c'));
        await until(() => !tabs().byID(a)!.isLoaded && container.read(openDocumentsProvider).length == 2);

        // Opening the file again shows (and reloads) the tab that has it.
        notifier().addFileManagerTab();
        await notifier().openDocument(tabs().activeID, pathA);
        expect(tabs().activeID, a);
        await until(() => tabs().byID(a)!.isLoaded);
        await until(() => container.read(openDocumentsProvider).length == 2);

        final unloaded = tabs().tabs.firstWhere((t) => t.isDocument && !t.isLoaded);
        await notifier().closeTab(unloaded.id);
        expect(tabs().byID(unloaded.id), isNull);
        expect(container.read(openDocumentsProvider), hasLength(2));
      });
    });
  });
}
