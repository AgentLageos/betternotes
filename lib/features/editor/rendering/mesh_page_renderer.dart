import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// FRB's own Int64List (BigInt-based on the web) for i64 vectors.
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' as frb show Int64List;

import '../../../core/utils/perf_log.dart';
import '../../../src/rust/api/mesh.dart';
import '../models/page/page_model.dart';
import '../models/page/stroke.dart';
import 'page_renderer.dart';
import 'pencil_grain.dart';

/// [PageRenderer] that draws strokes as GPU triangle meshes built in Rust (D15, R12-01).
///
/// Page changes go to Rust as deltas (sync calls that only store data); the meshes are built on a
/// Rust worker thread ([meshFetchPage]) and arrive as chunks of one colour each, drawn with
/// `Canvas.drawVertices`. Strokes being drawn get their mesh from [meshStroke], with the same
/// geometry, so a stroke looks the same before and after pen-up.
///
/// Detail levels (R8-03): each document draws at the level for its current zoom ([setLevel]); a
/// page keeps showing its previous level until the new one arrives. All chunks of a page are
/// re-sent after a change (R8-02 not done yet).
class MeshPageRenderer implements PageRenderer {
  MeshPageRenderer() {
    meshReset(); // Rust may still hold pages from before a hot restart
  }

  /// Measurement build (R8-03 stutter at level switches): logs level switches, every fetch with its
  /// timings and every frame over the 120 Hz budget, prefixed `bn_measure:`. Times are ms on the
  /// monotonic clock that frame timings use too, so the lines can be correlated.
  /// Switched on with the R9-07 measurement build (`--dart-define=BN_MEASURE=true`), which logs
  /// the frames ([PerfLog]).
  static const bool measure = PerfLog.enabled;

  static String _now() => (Timeline.now / 1000).toStringAsFixed(1);

  /// Pages open in Rust, with the latest version reported.
  final Map<PageKey, PageModel> _open = {};
  final Map<PageKey, PageMeshes> _meshes = {};

  /// Pages with a fetch running, and whether another one is needed when it returns.
  final Map<PageKey, bool> _fetching = {};

  /// Detail level per document (0 = finest); level 1 until the editor reports its zoom.
  final Map<int, int> _levels = {};

  int levelOf(int docID) => _levels[docID] ?? 1;

  /// Sets the detail level of a document (from its zoom, see [levelForScale]); its open pages are
  /// fetched again at that level.
  void setLevel(int docID, int level) {
    if (levelOf(docID) == level) return;
    if (measure) print('bn_measure: ${_now()} level ${levelOf(docID)} -> $level (doc $docID)');
    _levels[docID] = level;
    for (final key in _open.keys) {
      if (key.docID == docID) _fetch(key);
    }
  }

  /// Detail level of [docID] for a zoom of [scale] logical pixels per mm with [devicePixelRatio];
  /// the current level stays near its range boundaries, so zooming there doesn't switch back and forth.
  int levelForScale(int docID, double scale, double devicePixelRatio) =>
      meshLevelFor(pxPerMm: scale * devicePixelRatio, current: levelOf(docID));

  bool _coarseOverview = false;

  /// Coarser overview levels (developer setting, see `OVERVIEW_FROM` in `mesh_page.rs`): Rust drops
  /// their meshes, the open pages are fetched again.
  void setCoarseOverview(bool on) {
    if (on == _coarseOverview) return;
    _coarseOverview = on;
    meshSetCoarseOverview(enabled: on);
    for (final key in _open.keys.toList()) {
      _fetch(key);
    }
  }

  /// Futures waiting until a page version is shown.
  final Map<PageKey, List<(BigInt, Completer<void>)>> _waiters = {};

  /// Meshes of [key] for painting. Created on demand, so a page widget can listen to it before
  /// the page is shown.
  PageMeshes meshes(PageKey key) => _meshes.putIfAbsent(key, PageMeshes._);

  @override
  void showPage(PageKey key, PageModel page) {
    if (_open.containsKey(key)) {
      _open[key] = page;
      return;
    }
    _open[key] = page;
    final start = PerfLog.now();
    final background = _strokeData(page.backgroundStrokes);
    final strokes = _strokeData(page.strokes);
    final converted = PerfLog.now();
    meshOpenPage(
      doc: key.docID,
      page: key.pageID,
      background: background,
      strokes: strokes,
    );
    PerfLog.log('showPage ${key.pageID}: convert ${(converted - start).toStringAsFixed(1)} ms, '
        'meshOpenPage ${(PerfLog.now() - converted).toStringAsFixed(1)} ms (${strokes.length} strokes)');
    _fetch(key);
  }

  @override
  void hidePages(Iterable<PageKey> keys) {
    for (final key in keys) {
      if (_open.remove(key) == null) continue;
      final start = PerfLog.now();
      meshClosePage(doc: key.docID, page: key.pageID);
      final closed = PerfLog.now();
      _drop(key);
      PerfLog.log('hidePage ${key.pageID}: meshClosePage ${(closed - start).toStringAsFixed(1)} ms, '
          'drop meshes ${(PerfLog.now() - closed).toStringAsFixed(1)} ms');
    }
  }

  @override
  void closeDocument(int docID) {
    final keys = [for (final k in _open.keys) if (k.docID == docID) k];
    meshCloseDocument(doc: docID);
    _levels.remove(docID);
    for (final key in keys) {
      _open.remove(key);
      _drop(key);
    }
  }

  /// Completes when the change is on screen, so the page widget keeps drawing the committed
  /// strokes as active strokes until then (same mesh, so no visible change).
  @override
  Future<void> updateStrokes(PageKey key, PageModel page, List<Stroke> added, List<int> removedStrokeIDs) {
    if (!_open.containsKey(key)) return Future.value();
    _open[key] = page;
    BigInt version = BigInt.zero;
    if (removedStrokeIDs.isNotEmpty) {
      version = meshRemoveStrokes(doc: key.docID, page: key.pageID, ids: frb.Int64List.fromList(removedStrokeIDs));
    }
    if (added.isNotEmpty) {
      final positions = addedStrokePositions(page.strokes, added);
      version = positions == null
          ? meshAddStrokes(doc: key.docID, page: key.pageID, strokes: _strokeData(added), positions: const [])
          : meshAddStrokes(doc: key.docID, page: key.pageID,
              strokes: _strokeData([for (final p in positions) p.stroke]), positions: [for (final p in positions) p.index]);
    }
    return _changed(key, version);
  }

  @override
  Future<void> updateBackground(PageKey key, PageModel page) {
    if (!_open.containsKey(key)) return Future.value();
    _open[key] = page;
    final version = meshSetBackground(doc: key.docID, page: key.pageID, strokes: _strokeData(page.backgroundStrokes));
    return _changed(key, version);
  }

  /// Meshes don't depend on the page size.
  @override
  Future<void> resizePage(PageKey key, PageModel page) async {
    if (_open.containsKey(key)) _open[key] = page;
  }

  /// Strokes not drawn because Flutter draws a preview of them (being erased, or selected and
  /// moved). Replaces the previous set.
  void setHidden(PageKey key, Iterable<int> strokeIDs) {
    if (!_open.containsKey(key)) return;
    final version = meshSetHidden(doc: key.docID, page: key.pageID, ids: frb.Int64List.fromList(strokeIDs.toList()));
    unawaited(_changed(key, version));
  }

  // ---- strokes being drawn ----

  final Expando<_StrokeMeshCache> _strokeCache = Expando();

  /// Paints a stroke that isn't part of the page meshes yet (being drawn, a pending committed
  /// stroke, a moved selection). Its mesh is cached until its points change.
  /// Built at the document's detail level, like the page meshes, so pen-up shows no change.
  void paintStroke(Canvas canvas, Stroke stroke, int docID) {
    if (stroke.points.isEmpty) return;
    final level = levelOf(docID);
    final signature = Object.hashAll([
      level,
      _coarseOverview,
      stroke.color.toARGB32(),
      stroke.kind,
      stroke.dash,
      stroke.ink,
      for (final p in stroke.points) ...[p.pos.dx, p.pos.dy, p.width],
    ]);
    var cached = _strokeCache[stroke];
    if (cached == null || cached.signature != signature) {
      cached?.dispose();
      cached = _StrokeMeshCache(signature, [
        for (final c in meshStroke(stroke: _strokeData([stroke]).single, level: level)) _ColorMesh.fromChunk(c),
      ]);
      _strokeCache[stroke] = cached;
    }
    if (stroke.isPencil) {
      _paintLivePencil(canvas, stroke, cached.meshes);
      return;
    }
    for (final m in cached.meshes) {
      m.draw(canvas);
    }
  }

  /// A pencil stroke not yet in the page meshes (ET-04): its mesh isn't merged (that would run on
  /// the UI thread at every pen move), so it is drawn into a layer with replacing blend, where
  /// overlapping triangles write the same grain pixel instead of adding up, and the layer is shown
  /// at the pencil opacity: the same picture as the merged page mesh after pen-up.
  void _paintLivePencil(Canvas canvas, Stroke stroke, List<_ColorMesh> meshes) {
    var bounds = Rect.zero;
    var first = true;
    var width = 0.0;
    for (final p in stroke.points) {
      final r = Rect.fromCircle(center: p.pos, radius: 0);
      bounds = first ? r : bounds.expandToInclude(r);
      first = false;
      if (p.width > width) width = p.width;
    }
    canvas.saveLayer(bounds.inflate(width + 1), Paint()..color = Color.fromRGBO(0, 0, 0, Stroke.pencilOpacity));
    for (final m in meshes) {
      m.drawPencil(canvas, opacity: 1, blendMode: BlendMode.src);
    }
    canvas.restore();
  }

  // ---- internals ----

  Future<void> _changed(PageKey key, BigInt version) {
    if (version == BigInt.zero) return Future.value(); // page not open in Rust
    final completer = Completer<void>();
    (_waiters[key] ??= []).add((version, completer));
    _fetch(key);
    return completer.future;
  }

  /// Fetches the page's meshes at the document's level; a change (or level change) during a
  /// running fetch triggers one more fetch.
  void _fetch(PageKey key) {
    if (_fetching.containsKey(key)) {
      _fetching[key] = true;
      return;
    }
    _fetching[key] = false;
    final level = levelOf(key.docID);
    final watch = Stopwatch()..start();
    meshFetchPage(doc: key.docID, page: key.pageID, level: level).then((data) {
      final total = watch.elapsedMicroseconds / 1000;
      final again = _fetching.remove(key) ?? false;
      if (data != null && _open.containsKey(key)) {
        final applyWatch = Stopwatch()..start();
        meshes(key)._apply(data);
        if (measure) {
          final chunks = data.ink.length + data.background.length + data.markers.length;
          final vertices = [...data.ink, ...data.background, ...data.markers].fold<int>(0, (n, c) => n + c.positions.length ~/ 2);
          print('bn_measure: ${_now()} fetch page ${key.pageID} L$level: total ${total.toStringAsFixed(1)} ms '
              '(rust build ${(data.buildUs.toInt() / 1000).toStringAsFixed(1)} ms for ${data.built} strokes, '
              'pack ${(data.packUs.toInt() / 1000).toStringAsFixed(1)} ms), '
              'apply on UI thread ${(applyWatch.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms, '
              '$chunks chunks, $vertices vertices');
        }
        _completeWaiters(key, data.version);
        // Build the next finer level ahead, so zooming in shows it quickly.
        if (!again && level > 0 && level == levelOf(key.docID)) {
          final prepareWatch = Stopwatch()..start();
          meshPrepareLevel(doc: key.docID, page: key.pageID, level: level - 1).then((_) {
            if (measure) {
              print('bn_measure: ${_now()} prepared page ${key.pageID} L${level - 1}: '
                  '${(prepareWatch.elapsedMicroseconds / 1000).toStringAsFixed(1)} ms');
            }
          }).catchError((Object e) {
            print('mesh_page_renderer: preparing level ${level - 1} of $key failed: $e');
          });
        }
      }
      if (again && _open.containsKey(key)) _fetch(key);
    }, onError: (Object e) {
      _fetching.remove(key);
      print('mesh_page_renderer: fetch $key failed: $e');
    });
  }

  void _completeWaiters(PageKey key, BigInt shown) {
    final list = _waiters[key];
    if (list == null) return;
    list.removeWhere((w) {
      if (w.$1 > shown) return false;
      w.$2.complete();
      return true;
    });
  }

  void _drop(PageKey key) {
    _meshes.remove(key)?._clear();
    for (final w in _waiters.remove(key) ?? const []) {
      w.$2.complete();
    }
  }

  static List<MeshStroke> _strokeData(List<Stroke> strokes) => [
        for (final stroke in strokes)
          MeshStroke(
            id: stroke.strokeID,
            color: stroke.color.toARGB32(),
            smooth: stroke.kind == StrokeKind.freehand,
            marker: stroke.isMarker,
            dashOn: stroke.dash?.on ?? 0,
            dashOff: stroke.dash?.off ?? 0,
            solidFrom: stroke.dash?.solidFrom ?? 0,
            pencil: stroke.isPencil,
            points: stroke.meshPoints,
          ),
      ];
}

/// Meshes of one page; notifies when new ones arrived (the page repaints).
class PageMeshes extends ChangeNotifier {
  PageMeshes._();

  BigInt _version = BigInt.zero;
  int _level = -1;
  List<_ColorMesh> _background = const [];
  List<_ColorMesh> _ink = const [];
  List<_ColorMesh> _markers = const [];

  void _apply(MeshPageData data) {
    // Older than what is shown, or the same version and level again.
    if (data.version < _version || (data.version == _version && data.level == _level)) return;
    final old = [..._background, ..._ink, ..._markers];
    _version = data.version;
    _level = data.level;
    _background = [for (final c in data.background) _ColorMesh.fromChunk(c)];
    _ink = [for (final c in data.ink) _ColorMesh.fromChunk(c)];
    _markers = [for (final c in data.markers) _ColorMesh.fromChunk(c)];
    notifyListeners();
    // Pictures recorded before keep their own reference, so the old meshes can go now.
    for (final m in old) {
      m.dispose();
    }
  }

  void _clear() {
    for (final m in [..._background, ..._ink, ..._markers]) {
      m.dispose();
    }
    _background = const [];
    _ink = const [];
    _markers = const [];
    _version = BigInt.zero;
    _level = -1;
    notifyListeners();
  }

  /// Line pattern.
  void paintBackground(Canvas canvas) {
    for (final m in _background) {
      m.draw(canvas);
    }
  }

  /// Markers (ET-02), see-through, under the ink. Each colour comes merged without overlaps, so
  /// it never gets darker where markers cross. Colours are in [markerColors] order.
  void paintMarkers(Canvas canvas) {
    for (final m in _markers) {
      m.drawSeeThrough(canvas, Stroke.markerOpacity);
    }
  }

  /// Marker colours in drawing order (Rust orders them by first appearance on the page).
  List<int> get markerColors => [for (final m in _markers) m.color].toSet().toList();

  /// The markers of [color], see-through.
  void paintMarkersSeeThrough(Canvas canvas, int color) {
    for (final m in _markers) {
      if (m.color == color) m.drawSeeThrough(canvas, Stroke.markerOpacity);
    }
  }

  /// The markers of [color], solid (for a layer that applies the opacity).
  void paintMarkersSolid(Canvas canvas, int color) {
    for (final m in _markers) {
      if (m.color == color) m.draw(canvas);
    }
  }

  void paintInk(Canvas canvas) {
    for (final m in _ink) {
      m.draw(canvas);
    }
  }
}

class _ColorMesh {
  _ColorMesh.fromChunk(MeshChunk c)
      : color = c.color,
        pencil = c.pencil,
        _paint = (Paint()..color = Color(c.color)),
        vertices = ui.Vertices.raw(ui.VertexMode.triangles, c.positions, indices: c.indices);

  /// 0xAARRGGBB
  final int color;
  /// Pencil chunk: drawn with the grain of its colour (ET-04).
  final bool pencil;
  final Paint _paint;
  final ui.Vertices vertices;
  Paint? _seeThrough;

  /// Pencil: the colour's grain texture at [opacity] (plain colour while the texture is made).
  void drawPencil(Canvas canvas, {double opacity = Stroke.pencilOpacity, BlendMode blendMode = BlendMode.srcOver}) {
    final shader = PencilGrain.instance.shaderFor(color);
    final paint = Paint()..blendMode = blendMode;
    if (shader != null) {
      paint
        ..shader = shader
        ..color = Color.fromRGBO(255, 255, 255, opacity);
    } else {
      paint.color = Color(color).withValues(alpha: Color(color).a * opacity * 0.65); // about the grain's average
    }
    canvas.drawVertices(vertices, BlendMode.srcOver, paint);
  }

  /// Drawn with its colour at [opacity] (markers: merged, so no overlaps add up).
  void drawSeeThrough(Canvas canvas, double opacity) {
    final paint = _seeThrough ??= Paint()..color = Color(color).withValues(alpha: Color(color).a * opacity);
    canvas.drawVertices(vertices, BlendMode.srcOver, paint);
  }

  /// Plain meshes without vertex colours, drawn in the paint's colour (srcOver; Impeller's MSAA
  /// smooths the edges, design doc §4.5).
  void draw(Canvas canvas) => pencil ? drawPencil(canvas) : canvas.drawVertices(vertices, BlendMode.srcOver, _paint);

  void dispose() => vertices.dispose();
}

class _StrokeMeshCache {
  _StrokeMeshCache(this.signature, this.meshes);

  final int signature;
  final List<_ColorMesh> meshes;

  void dispose() {
    for (final m in meshes) {
      m.dispose();
    }
  }
}

/// The mesh renderer, shared by all documents that use it. Only created when the developer
/// setting is on (the Rust library must be loaded).
final meshPageRendererProvider = Provider<MeshPageRenderer>((ref) {
  final renderer = MeshPageRenderer()..setCoarseOverview(ref.read(meshCoarseOverviewProvider));
  ref.listen(meshCoarseOverviewProvider, (_, on) => renderer.setCoarseOverview(on));
  return renderer;
});

/// Coarser overview levels in the mesh renderer (developer setting). Set by the settings notifier.
final meshCoarseOverviewProvider = NotifierProvider<MeshCoarseOverviewNotifier, bool>(MeshCoarseOverviewNotifier.new);

class MeshCoarseOverviewNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool value) => state = value;
}

/// Whether newly opened documents use the mesh renderer (the default; the classic Dart renderer is
/// the fallback, Settings → Editor → Renderer, R11-02). Set by the settings notifier; a separate
/// provider so documents don't depend on the settings file (tests).
final meshRendererEnabledProvider = NotifierProvider<MeshRendererEnabledNotifier, bool>(MeshRendererEnabledNotifier.new);

class MeshRendererEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void set(bool value) => state = value;
}
