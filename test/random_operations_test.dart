import 'dart:io';
import 'dart:math';

import 'package:betternotes/core/bnf/bnf_repository.dart';
import 'package:betternotes/features/editor/editing/partial_erase.dart';
import 'package:betternotes/features/editor/data/document_file.dart';
import 'package:betternotes/features/editor/models/page/document_model.dart';
import 'package:betternotes/features/editor/models/page/page_model.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/rendering/mesh_page_renderer.dart' show meshRendererEnabledProvider;
import 'package:betternotes/features/editor/rendering/tile_renderer.dart';
import 'package:betternotes/core/providers/global_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// ROADMAP T-01: random operation sequences against [DocumentNotifier] with a real `.bnf` file.
///
/// A simple reference model (page order + strokes per page, with snapshot-based undo history)
/// runs alongside. After every operation the notifier's page list and loaded pages are compared
/// with it; after every save the file is reopened and every page compared as well.
///
/// Reproduce a failure with the printed seed: `BN_SEED=<seed> flutter test test/random_operations_test.dart`.
/// `BN_OPS` changes the number of operations per run, `BN_SEEDS=<n>` runs the seeds 1..n.

/// Page order and strokes (by ID, in drawing order: map insertion order) of a document.
class _Snapshot {
  _Snapshot(this.pageList, this.strokes);

  final List<int> pageList;
  final Map<int, Map<int, Stroke>> strokes;

  _Snapshot copy() => _Snapshot([...pageList], {for (final e in strokes.entries) e.key: {...e.value}});
}

/// The reference model. One snapshot per state; undo/redo move through them like the
/// notifier's command history (same cap).
class _Reference {
  _Reference(_Snapshot initial, this.maxCommands) : _states = [initial];

  final int maxCommands;
  List<_Snapshot> _states;
  int _index = 0;

  _Snapshot get current => _states[_index];

  /// Records a change made by [change] on a copy of the current state.
  void apply(void Function(_Snapshot s) change) {
    final next = current.copy();
    change(next);
    _states = [..._states.take(_index + 1), next];
    if (_states.length > maxCommands + 1) _states = _states.sublist(_states.length - maxCommands - 1);
    _index = _states.length - 1;
  }

  void undo() => _index = max(0, _index - 1);
  void redo() => _index = min(_states.length - 1, _index + 1);

  /// History ends when the document is closed.
  void resetHistory() {
    _states = [current];
    _index = 0;
  }
}

void main() {
  final envSeed = int.tryParse(Platform.environment['BN_SEED'] ?? '');
  final operations = int.tryParse(Platform.environment['BN_OPS'] ?? '') ?? 150;
  final seedCount = int.tryParse(Platform.environment['BN_SEEDS'] ?? '') ?? 3;
  final seeds = envSeed != null ? [envSeed] : [for (var i = 1; i <= seedCount; i++) i];

  late Directory dir;
  late ProviderContainer container;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('random_operations_test');
    container = ProviderContainer();
    // Document data only: the classic Dart renderer, which needs no Rust library (the app default is mesh).
    container.read(meshRendererEnabledProvider.notifier).set(false);
  });

  tearDown(() async {
    container.dispose();
    await dir.delete(recursive: true);
  });

  for (final seed in seeds) {
    testWidgets('random operations, seed $seed', (tester) async {
      await tester.runAsync(() async {
        final random = Random(seed);
        final log = <String>[];
        try {
          await _run(container, p.join(dir.path, 'doc.bnf'), random, operations, log);
        } catch (_) {
          print('random_operations_test: FAILED with seed $seed after ${log.length} operations '
              '(rerun: BN_SEED=$seed flutter test test/random_operations_test.dart)');
          print('random_operations_test: last operations:\n  ${log.skip(max(0, log.length - 20)).join('\n  ')}');
          rethrow;
        }
      });
    });
  }
}

Future<void> _run(ProviderContainer container, String path, Random random, int operations, List<String> log) async {
  // Start with 4 pages, a few strokes each.
  final initialPages = [
    for (var i = 0; i < 4; i++)
      PageModel(pageWidth: 210, pageHeight: 100.0 + 50 * i, strokes: [for (var j = 0; j < 3; j++) _randomStroke(random)]),
  ];
  await (await createDocumentFile(path, DocumentModel(
    pages: initialPages,
    created: DateTime(2026),
    author: 'a',
    title: 't',
    pageList: [for (final page in initialPages) page.pageID],
    pageHeights: [for (final page in initialPages) page.pageHeight],
  ))).close();

  final openDocs = container.read(openDocumentsProvider.notifier);
  var docID = (await openDocs.open(path))!;
  DocumentNotifier notifier() => container.read(documentProvider(docID).notifier);
  DocumentModel doc() => container.read(documentProvider(docID));

  final reference = _Reference(
    _Snapshot([for (final page in initialPages) page.pageID],
        {for (final page in initialPages) page.pageID: {for (final s in page.strokes) s.strokeID: s}}),
    doc().maxAmountCommands,
  );

  /// Closes the document after background rendering has finished.
  Future<void> close() async {
    final renderer = container.read(tileRendererProvider);
    for (var i = 0; i < 200 && !renderer.isIdle; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await openDocs.close(docID);
  }

  int randomPage() => reference.current.pageList[random.nextInt(reference.current.pageList.length)];

  for (var op = 0; op < operations; op++) {
    final roll = random.nextInt(100);
    final r = reference.current;

    if (roll < 25) {
      final pageID = randomPage();
      final stroke = _randomStroke(random);
      log.add('$op: add stroke ${stroke.strokeID} to page $pageID');
      await notifier().modifyElements(pageID, [stroke], [], [], []);
      reference.apply((s) => s.strokes[pageID]![stroke.strokeID] = stroke);
    } else if (roll < 31) {
      // Partial eraser (R10-02): a stroke is cut; its pieces take its place in the stroke order.
      final pageID = randomPage();
      if (r.strokes[pageID]!.isEmpty) continue;
      final original = r.strokes[pageID]!.values.elementAt(random.nextInt(r.strokes[pageID]!.length));
      final center = original.points[random.nextInt(original.points.length)].pos + Offset(random.nextDouble() - 0.5, 0);
      final pieces = cutStroke(original, center, 0.3 + random.nextDouble() * 2)?.map((p) => p.frozen()).toList();
      if (pieces == null) continue;
      final position = r.strokes[pageID]!.keys.toList().indexOf(original.strokeID);
      log.add('$op: cut stroke ${original.strokeID} on page $pageID into ${pieces.length} piece(s)');
      await notifier().modifyElements(pageID, pieces, [], [original.strokeID], [],
          addStrokeIndexes: [for (var i = 0; i < pieces.length; i++) position + i]);
      reference.apply((s) {
        final entries = s.strokes[pageID]!.entries.toList();
        s.strokes[pageID] = {
          for (final e in entries)
            if (e.key == original.strokeID) ...{for (final piece in pieces) piece.strokeID: piece} else e.key: e.value,
        };
      });
    } else if (roll < 37) {
      // Erase (the eraser removes whole strokes).
      final pageID = randomPage();
      if (r.strokes[pageID]!.isEmpty) continue;
      final ids = r.strokes[pageID]!.keys.toList();
      final strokeID = ids[random.nextInt(ids.length)];
      log.add('$op: erase stroke $strokeID on page $pageID');
      await notifier().modifyElements(pageID, [], [], [strokeID], []);
      reference.apply((s) => s.strokes[pageID]!.remove(strokeID));
    } else if (roll < 45) {
      // Move a stroke like a selection move: a moved copy with the same ID replaces it.
      final pageID = randomPage();
      if (r.strokes[pageID]!.isEmpty) continue;
      final original = r.strokes[pageID]!.values.elementAt(random.nextInt(r.strokes[pageID]!.length));
      final dx = random.nextInt(20) - 10.0;
      final moved = original.copyWith(points: [for (final pt in original.points) pt.copyWith(pos: pt.pos + Offset(dx, 1))]);
      log.add('$op: move stroke ${original.strokeID} on page $pageID by $dx');
      await notifier().modifyElements(pageID, [moved], [], [original.strokeID], []);
      reference.apply((s) => s.strokes[pageID]!
        ..remove(moved.strokeID) // a moved stroke goes on top
        ..[moved.strokeID] = moved);
    } else if (roll < 51) {
      final index = random.nextInt(r.pageList.length + 1);
      log.add('$op: add page at $index');
      await notifier().modifyPages([PageModel(pageWidth: 210, pageHeight: 80)], [index], []);
      final newID = doc().pageList[index]; // the notifier may give the page a new ID
      reference.apply((s) {
        s.pageList.insert(index, newID);
        s.strokes[newID] = {};
      });
    } else if (roll < 56) {
      if (r.pageList.length < 2) continue;
      final pageID = randomPage();
      log.add('$op: delete page $pageID');
      await notifier().modifyPages([], [], [pageID]);
      reference.apply((s) {
        s.pageList.remove(pageID);
        s.strokes.remove(pageID);
      });
    } else if (roll < 71) {
      final index = random.nextInt(r.pageList.length);
      final wait = random.nextBool();
      log.add('$op: go to page $index${wait ? ', wait for loading' : ''}');
      await notifier().setCurrentPageIndex(index);
      if (wait) await notifier().loadWindowPages();
    } else if (roll < 81) {
      log.add('$op: undo');
      await notifier().undo();
      reference.undo();
    } else if (roll < 89) {
      log.add('$op: redo');
      await notifier().redo();
      reference.redo();
    } else if (roll < 97) {
      log.add('$op: save');
      await notifier().save();
      await _expectFile(path, reference.current, 'after save (op $op)');
    } else {
      // Closing saves, drops deleted pages and compacts if worthwhile.
      log.add('$op: close and reopen');
      await close();
      await _expectFile(path, reference.current, 'after close (op $op)', onlyListedPages: true);
      docID = (await openDocs.open(path))!;
      reference.resetHistory();
    }

    _expectState(doc(), reference.current, 'after op $op');
  }

  await close();
  await _expectFile(path, reference.current, 'at the end', onlyListedPages: true);
}

/// A stroke as the document stores it ([Stroke.frozen] doubles a single point).
Stroke _randomStroke(Random random) {
  final start = Offset(random.nextInt(200).toDouble(), random.nextInt(100).toDouble());
  return Stroke(
    color: Color(0xFF000000 | random.nextInt(0xFFFFFF)),
    width: 0.5 + random.nextInt(8) * 0.25,
    kind: random.nextInt(4) == 0 ? StrokeKind.shape : StrokeKind.freehand,
    ink: random.nextInt(2) == 0 ? StrokeInk.pen : StrokeInk.values[random.nextInt(StrokeInk.values.length)],
    dash: random.nextInt(4) == 0 ? StrokeDash(on: random.nextInt(3).toDouble(), off: 1 + random.nextInt(3).toDouble(), solidFrom: random.nextInt(4)) : null,
    points: [
      for (var i = 0; i < 1 + random.nextInt(6); i++)
        PointModel(pos: start + Offset(i * 1.5, random.nextInt(5) * 0.5), width: 0.5 + random.nextInt(4) * 0.25),
    ],
  ).frozen();
}

/// The notifier's page list and its loaded pages match [expected].
void _expectState(DocumentModel doc, _Snapshot expected, String when) {
  expect(doc.pageList, expected.pageList, reason: 'page list $when');
  expect(doc.pageHeights.length, doc.pageList.length, reason: 'page heights $when');
  for (final page in doc.pages) {
    if (page.isTemp) continue;
    expect(expected.strokes.containsKey(page.pageID), isTrue, reason: 'loaded page ${page.pageID} is not in the document $when');
    _expectStrokes(page.strokes, expected.strokes[page.pageID]!, 'page ${page.pageID} in memory $when');
  }
}

/// Reopens the file and compares the page list and every page with [expected].
/// [onlyListedPages]: the file holds no other pages (true after closing).
Future<void> _expectFile(String path, _Snapshot expected, String when, {bool onlyListedPages = false}) async {
  final repo = await BnfRepository.open(path);
  try {
    expect((repo.metadata['pageList'] as List).cast<num>().map((e) => e.toInt()).toList(), expected.pageList,
        reason: 'page list in the file $when');
    if (onlyListedPages) expect(repo.pageIDs, expected.pageList.toSet(), reason: 'pages in the file $when');
    final records = await repo.readPages(expected.pageList);
    final pages = await decodePages(repo, [for (final id in expected.pageList) records[id]!]);
    for (final page in pages) {
      _expectStrokes(page.strokes, expected.strokes[page.pageID]!, 'page ${page.pageID} in the file $when');
    }
  } finally {
    await repo.close();
  }
}

/// Same strokes in the same order (drawing order), same style and points.
void _expectStrokes(List<Stroke> actual, Map<int, Stroke> expected, String what) {
  expect([for (final s in actual) s.strokeID], expected.keys.toList(), reason: 'stroke IDs (in order) of $what');
  for (final s in actual) {
    final e = expected[s.strokeID]!;
    expect(s.color.toARGB32(), e.color.toARGB32(), reason: 'colour of stroke ${s.strokeID} on $what');
    expect(s.width, e.width, reason: 'width of stroke ${s.strokeID} on $what');
    expect(s.kind, e.kind, reason: 'kind of stroke ${s.strokeID} on $what');
    expect(s.ink, e.ink, reason: 'ink of stroke ${s.strokeID} on $what');
    expect(s.dash, e.dash, reason: 'dash of stroke ${s.strokeID} on $what');
    expect([for (final pt in s.points) (pt.pos, pt.width)], [for (final pt in e.points) (pt.pos, pt.width)],
        reason: 'points of stroke ${s.strokeID} on $what');
  }
}
