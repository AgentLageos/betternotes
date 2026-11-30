import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/features/editor/data/document_file.dart';
import 'package:frognotes/features/editor/models/page/document_model.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:frognotes/features/tabs/tabs_notifier.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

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

  Future<String> createNote(String name) async {
    final page = PageModel(pageWidth: 100, pageHeight: 150);
    final path = p.join(notes, '$name.bnf');
    await (await createDocumentFile(path, DocumentModel(
      pages: [page],
      created: DateTime(2026),
      author: 'a',
      title: 't',
      pageList: [page.pageID],
      pageHeights: [page.pageHeight],
      pageWidths: [page.pageWidth],
    ))).close();
    return path;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    home = await Directory.systemTemp.createTemp('tabs_test');
    notes = p.join(home.path, 'frognotes');
    await Directory(p.join(notes, 'sub')).create(recursive: true);
    container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(home.path, p.join(notes, 'sub'))),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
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
}
