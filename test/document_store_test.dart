import 'dart:async';
import 'dart:io';

import 'package:betternotes/features/editor/data/document_file.dart';
import 'package:betternotes/features/editor/data/document_store.dart';
import 'package:betternotes/features/editor/models/page/document_model.dart';
import 'package:betternotes/features/editor/models/page/page_model.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('document_store_test'));
  tearDown(() async => dir.delete(recursive: true));

  // A page that leaves the loaded window is saved in the background; if it comes back right away,
  // the load must not read the older version from the file (found by random_operations_test).
  testWidgets('loading a page waits for its queued save', (tester) async {
    await tester.runAsync(() async {
      final path = p.join(dir.path, 'doc.bnf');
      final page = PageModel(pageWidth: 210, pageHeight: 100);
      final doc = DocumentModel(pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [100]);
      await (await createDocumentFile(path, doc)).close();

      final store = await DocumentStore.open(path);
      final stroke = Stroke(color: Colors.black, width: 1,
          points: [PointModel(pos: const Offset(1, 1), width: 1), PointModel(pos: const Offset(2, 2), width: 1)]).frozen();
      final changed = page.copyWith(strokes: [stroke]);

      unawaited(store.save([changed], () => doc.copyWith(pages: [changed]).toMetadata()));
      final loaded = await store.loadPages([page.pageID]);
      expect(loaded.single.strokes.map((s) => s.strokeID), [stroke.strokeID]);
      await store.close({page.pageID});
    });
  });

  // Pages identical to the version in the file are not encoded again (R9-07). An older page
  // object coming back (undo) after a newer version was saved must still be written.
  testWidgets('a page restored to an older object after a save is written again', (tester) async {
    await tester.runAsync(() async {
      final path = p.join(dir.path, 'doc.bnf');
      final page = PageModel(pageWidth: 210, pageHeight: 100);
      final doc = DocumentModel(pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [100]);
      await (await createDocumentFile(path, doc)).close();
      Map<String, dynamic> metadata() => doc.toMetadata();

      var store = await DocumentStore.open(path);
      final loaded = (await store.loadPages([page.pageID])).single;
      final stroke = Stroke(color: Colors.black, width: 1,
          points: [PointModel(pos: const Offset(1, 1), width: 1), PointModel(pos: const Offset(2, 2), width: 1)]).frozen();
      final edited = loaded.copyWith(strokes: [stroke]);

      await store.save([loaded], metadata); // unchanged: skipped
      await store.save([edited], metadata);
      await store.close({page.pageID});
      store = await DocumentStore.open(path);
      expect((await store.loadPages([page.pageID])).single.strokes.map((s) => s.strokeID), [stroke.strokeID]);
      await store.close({page.pageID});

      // Undo brings back the object loaded first; the file holds the edited version by now.
      store = await DocumentStore.open(path);
      await store.loadPages([page.pageID]);
      await store.save([edited], metadata);
      await store.save([loaded], metadata);
      await store.close({page.pageID});
      store = await DocumentStore.open(path);
      expect((await store.loadPages([page.pageID])).single.strokes, isEmpty);
      await store.close({page.pageID});
    });
  });

  // The backup (P6-07) copies the file inside exclusive(): it must start after the saves requested
  // before it, and saves requested meanwhile must wait, so it never copies a half-written file.
  testWidgets('exclusive runs between saves', (tester) async {
    await tester.runAsync(() async {
      final path = p.join(dir.path, 'doc.bnf');
      final page = PageModel(pageWidth: 210, pageHeight: 100);
      final doc = DocumentModel(pages: [page], created: DateTime(2026), author: 'a', title: 't',
          pageList: [page.pageID], pageHeights: [100]);
      await (await createDocumentFile(path, doc)).close();
      final store = await DocumentStore.open(path);
      final stroke = Stroke(color: Colors.black, width: 1,
          points: [PointModel(pos: const Offset(1, 1), width: 1), PointModel(pos: const Offset(2, 2), width: 1)]).frozen();
      final first = page.copyWith(strokes: [stroke]);
      final second = page.copyWith(strokes: [stroke, stroke.copy()]);

      final initial = await File(path).length();
      unawaited(store.save([first], () => doc.copyWith(pages: [first]).toMetadata()));
      late int duringCopy;
      final copied = store.exclusive(() async {
        duringCopy = await File(path).length();
        expect(duringCopy, greaterThan(initial), reason: 'the save requested before is written');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(await File(path).length(), duringCopy, reason: 'no write while the copy runs');
      });
      final saved = store.save([second], () => doc.copyWith(pages: [second]).toMetadata());
      await copied;
      await saved;
      expect(await File(path).length(), greaterThan(duringCopy), reason: 'the save requested meanwhile ran afterwards');
      await store.close({page.pageID});
    });
  });
}
