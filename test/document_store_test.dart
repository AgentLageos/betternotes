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
}
