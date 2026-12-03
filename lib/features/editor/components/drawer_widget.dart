
import 'package:frognotes/core/utils/perf_log.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:frognotes/core/utils/draw_strokes.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/global_providers.dart';
import '../models/page/page_model.dart';
import '../models/page/image_model.dart';
import '../models/page/text_box_model.dart';
import '../models/page/tile.dart';
import '../rendering/page_tiles.dart';
import '../rendering/mesh_page_renderer.dart';
import '../rendering/decoded_images.dart';
import '../rendering/pdf_pages.dart';
import '../rendering/pencil_grain.dart';
import 'laser_trail.dart';
import '../editing/line_curve.dart';


/// The strokes drawn above the page while the user works: strokes being drawn, committed strokes
/// not yet in the page meshes or tiles, a selection being moved, and the laser. Read through
/// getters, so the painter always sees the page widget's current lists. The page widget calls
/// [changed] on pen moves: only the live layer repaints, the page layer and the page widget are
/// not rebuilt (R9-03).
class LiveStrokes extends ChangeNotifier {
  LiveStrokes({required this.active, required this.laser, required this.selection, LineCurve? Function()? curve})
      : curve = curve ?? _noCurve;

  final List<Stroke> Function() active;
  final List<LaserTrace> Function() laser;
  final LiveSelection? Function() selection;
  /// A line tool curve whose handles are shown (ET-03), or null.
  final LineCurve? Function() curve;

  static LineCurve? _noCurve() => null;

  /// Markers among [active] (ET-02). With the mesh renderer the page layer draws them (under the
  /// ink), so it repaints with [markerChanges] while there are any.
  List<Stroke> markers() => [for (final s in active()) if (s.isMarker) s];

  final _Notifier _markerChanges = _Notifier();
  bool _hadMarkers = false;

  /// Notifies when markers among the active strokes changed (and once after the last one left).
  Listenable get markerChanges => _markerChanges;

  void changed() {
    notifyListeners();
    final hasMarkers = active().any((s) => s.isMarker);
    if (hasMarkers || _hadMarkers) {
      _markerChanges.notify();
    }
    _hadMarkers = hasMarkers;
  }

  @override
  void dispose() {
    _markerChanges.dispose();
    super.dispose();
  }
}


class _Notifier extends ChangeNotifier {
  void notify() => notifyListeners();
}


/// The selection being edited (R10-03): its strokes are drawn with [transform] (move and rotate
/// change only the matrix, so the strokes' meshes are reused while dragging), on top of a wider
/// copy in [highlight] colour if set; its images are drawn at their current place, its text boxes
/// through [transform] like the strokes (no new layout while dragging).
class LiveSelection {
  final List<Stroke> strokes;
  final Matrix4 transform;
  final List<ImageModel> images;
  final List<TextBoxModel> texts;
  final Color? highlight;

  const LiveSelection({required this.strokes, required this.transform, required this.images, this.texts = const [], this.highlight});
}


class DrawerWidget extends ConsumerStatefulWidget {
  final int pageID;
  final int docID;
  final LiveStrokes live;
  final List<Stroke> erasedStrokes;
  /// Images not drawn by the page (selected; the live layer draws them where they are moved).
  final List<ImageModel> erasedImages;
  /// Text boxes not drawn by the page (selected, or open for typing).
  final Set<int> hiddenTextIDs;

  const DrawerWidget({
    super.key,
    required this.pageID,
    required this.docID,
    required this.live,
    required this.erasedStrokes,
    this.erasedImages = const [],
    this.hiddenTextIDs = const {},
  });


  @override
  ConsumerState<ConsumerStatefulWidget> createState() => DrawerWidgetState();
}


class DrawerWidgetState extends ConsumerState<DrawerWidget> {

  late final docID = widget.docID;
  late final pageID = widget.pageID;
  late final PageKey pageKey = (docID: docID, pageID: pageID);

  late final debugMode = ref.read(settingsProvider).debugMode;

  /// Set when the document uses the mesh renderer (R12-01).
  late final MeshPageRenderer? meshRenderer = switch (ref.read(documentProvider(docID).notifier).renderer) {
    MeshPageRenderer r => r,
    _ => null,
  };

  /// Hidden stroke IDs last sent to Rust.
  Set<int> _hidden = const {};

  // ============================================================
  // PDF background (M6)
  // ============================================================

  /// Pictures of the page's PDF background, while it has one.
  PdfPageImages? _pdf;
  Listenable? _viewport;
  Timer? _detailTimer;

  /// Detail is rendered once zooming/scrolling has rested this long.
  static const _detailDelay = Duration(milliseconds: 150);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final viewport = EditorViewport.of(context);
    if (!identical(viewport, _viewport)) {
      _viewport?.removeListener(_viewChanged);
      _viewport = viewport;
      viewport?.addListener(_viewChanged);
    }
  }

  /// The pictures for [page]'s PDF background (null without one); the base picture is rendered for
  /// fit-width zoom on this screen.
  PdfPageImages? _pdfFor(PageModel page) {
    final background = page.pdfBackground;
    final current = _pdf;
    if (current != null && current.background == background && current.pageSize == Size(page.pageWidth, page.pageHeight)) {
      return current;
    }
    current?.dispose();
    _pdf = null;
    if (background == null) return null;
    final store = ref.read(documentProvider(docID).notifier).store;
    final pdf = _pdf = PdfPageImages(pdfs: PdfDocuments.of(docID, store), background: background,
        pageSize: Size(page.pageWidth, page.pageHeight));
    final screen = MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context);
    unawaited(pdf.ensureBase(screen / page.pageWidth));
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateDetail());     //opened zoomed in
    return pdf;
  }

  void _viewChanged() {
    if (_pdf == null) return;
    _detailTimer?.cancel();
    _detailTimer = Timer(_detailDelay, _updateDetail);
  }

  /// Asks for detail of the part of the page on screen at the current zoom.
  void _updateDetail() {
    final pdf = _pdf;
    if (pdf == null || !mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final toScreen = box.getTransformTo(null);
    final pageRect = Offset.zero & pdf.pageSize;
    final screen = Offset.zero & MediaQuery.sizeOf(context);
    final visibleOnScreen = MatrixUtils.transformRect(toScreen, pageRect).intersect(screen);
    if (visibleOnScreen.isEmpty || visibleOnScreen.width <= 0 || visibleOnScreen.height <= 0) {
      pdf.showDetail(Rect.zero, 0);
      return;
    }
    final toPage = Matrix4.tryInvert(toScreen);
    if (toPage == null) return;
    final visible = MatrixUtils.transformRect(toPage, visibleOnScreen).intersect(pageRect);
    final pxPerMm = toScreen.getMaxScaleOnAxis() * MediaQuery.devicePixelRatioOf(context);
    pdf.showDetail(visible, pxPerMm);
  }

  @override
  void dispose() {
    _detailTimer?.cancel();
    _viewport?.removeListener(_viewChanged);
    _pdf?.dispose();
    super.dispose();
  }

  /// Strokes being erased or moved by a selection are drawn as active strokes (or not at all), so
  /// the page meshes must not contain them.
  void _updateHidden(List<Stroke> erasedStrokes) {
    final ids = {for (final s in erasedStrokes) s.strokeID};
    if (ids.length == _hidden.length && ids.containsAll(_hidden)) return;
    _hidden = ids;
    meshRenderer?.setHidden(pageKey, ids);
  }

  @override
  Widget build(BuildContext context) {
    final erasedStrokes = widget.erasedStrokes;

    final page = ref.watch(documentProvider(docID).select((doc) => doc.pages.where((p) => p.pageID == pageID).firstOrNull));

    if (page == null) {
      return const SizedBox();
    }

    // The page widget keeps committed strokes in its live strokes until the renderer shows them
    // (PageRenderer.updateStrokes completes), so no extra frames of the old strokes are needed.

    if (meshRenderer != null) _updateHidden(erasedStrokes);
    final meshes = meshRenderer?.meshes(pageKey);
    // Watched as a whole: the grid is updated in place, only the version changes.
    final tiles = meshRenderer != null ? null : ref.watch(pageTilesProvider.select((m) => m[pageKey]));

    final size = Size(page.pageWidth, page.pageHeight);
    // Two layers, each behind its own repaint boundary (R9-03): the page repaints when the page,
    // its meshes or tiles, or the erased strokes change; the live layer on every pen move.
    return ClipRect(
      child: Stack(
        children: [
          RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: PagePainter(
                tiles: tiles?.grid ?? const <List<Tile>>[],
                tilesVersion: tiles?.version ?? 0,
                meshes: meshes,
                live: meshRenderer != null ? widget.live : null,
                meshRenderer: meshRenderer,
                docID: docID,
                erasedStrokes: List.unmodifiable(erasedStrokes),
                hiddenImageIDs: {for (final image in widget.erasedImages) image.imageID},
                hiddenTextIDs: widget.hiddenTextIDs,
                page: page,
                debugMode: debugMode,
                pdf: _pdfFor(page),
              ),
            ),
          ),
          RepaintBoundary(
            child: CustomPaint(
              size: size,
              painter: LivePainter(live: widget.live, meshRenderer: meshRenderer, docID: docID),
            ),
          ),
        ],
      ),
    );
  }
}


/// Draws [image] with its decoded picture, if that is ready (else nothing; the page repaints when it
/// is, see [DecodedImages]). The picture is looked up on every paint and never kept.
void _drawImage(Canvas canvas, ImageModel image) {
  final pixels = DecodedImages.instance.image(image);
  if (pixels != null) _drawRotated(canvas, pixels, image.position, image.width, image.height, image.rotation);
}

/// Draws [image] into the rectangle at [position] with [width] × [height], rotated about its centre.
void _drawRotated(Canvas canvas, ui.Image image, Offset position, double width, double height, double rotation) {
  final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
  final dst = Rect.fromPoints(position, position + Offset(width, height));
  final center = dst.center;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.rotate(rotation);
  canvas.translate(-center.dx, -center.dy);
  canvas.drawImageRect(image, src, dst, Paint());
  canvas.restore();
}


/// Paints one page: background, images and ink.
///
/// Two renderers share this painter (D21): with the mesh renderer [meshes] holds the page and
/// [tiles] is empty; with the classic Dart renderer [meshes] is null and the page comes from the
/// raster [tiles]. Strokes in [erasedStrokes] must not show: the mesh renderer hides them in Rust
/// (`DrawerWidgetState._updateHidden`), the Dart renderer skips the tiles they touch and redraws
/// those tiles' other strokes directly. Strokes being drawn are painted by [LivePainter] on top,
/// except markers with the mesh renderer (ET-02): they belong under the ink, so this painter draws
/// them from [live], each colour in one layer with the page's markers of that colour (solid inside
/// the layer, see-through as a whole), so they never get darker where they overlap and look the
/// same before and after pen-up.
class PagePainter extends CustomPainter {
  /// Raster tiles of the Dart renderer (empty with the mesh renderer), updated in place.
  final List<List<Tile>> tiles;
  /// Changes whenever [tiles] were updated (`PageTiles.version`).
  final int tilesVersion;
  /// Meshes of the mesh renderer (null otherwise); repaints when new ones arrive.
  final PageMeshes? meshes;
  /// A snapshot: the page widget changes its list in place.
  final List<Stroke> erasedStrokes;
  /// Images drawn by [LivePainter] instead (selected and being moved).
  final Set<int> hiddenImageIDs;
  /// Text boxes drawn elsewhere (selected) or not at all (open in the text field).
  final Set<int> hiddenTextIDs;
  final PageModel page;
  final bool debugMode;
  /// Live strokes whose markers this painter draws (mesh renderer only).
  final LiveStrokes? live;
  final MeshPageRenderer? meshRenderer;
  final int docID;
  /// The live markers when this painter was created (a rebuild that changed them repaints).
  final List<Stroke> _liveMarkers;
  /// The page's PDF background, drawn under everything else (repaints when its pictures change).
  final PdfPageImages? pdf;

  PagePainter({
    required this.tiles,
    required this.tilesVersion,
    this.meshes,
    this.live,
    this.meshRenderer,
    this.docID = 0,
    required this.erasedStrokes,
    this.hiddenImageIDs = const {},
    this.hiddenTextIDs = const {},
    required this.page,
    required this.debugMode,
    this.pdf,
  }) : _liveMarkers = live?.markers() ?? const [],
       // the grain: pencil chunks drawn plain until their texture is ready (ET-04)
       // decoded images: pages repaint when a picture is ready
       super(repaint: Listenable.merge([meshes, live?.markerChanges, if (meshes != null) PencilGrain.instance, DecodedImages.instance, pdf,
         if (page.texts.isNotEmpty) TextLayouts.instance]));

  @override
  void paint(Canvas canvas, Size size) {
    PerfLog.count('page paint');
    pdf?.paint(canvas);                           //PDF page under everything
    meshes?.paintBackground(canvas);              //background (line pattern)
    _paintTileBackgrounds(canvas);
    _paintImages(canvas);                         //images lie between background and ink
    _paintMarkers(canvas, size);                  //markers under text and ink (a highlighter)
    _paintTexts(canvas);                          //typed text above markers, under the ink
    meshes?.paintInk(canvas);                     //ink
    final redrawIDs = _paintTileInk(canvas);
    if (redrawIDs.isNotEmpty) {
      drawStrokes(canvas, page.strokes.where((s) => redrawIDs.contains(s.strokeID)).toList(), 1, 0);
    }
  }

  /// Markers (mesh renderer): the page's merged markers see-through; colours with markers being
  /// drawn (or pending) go into a layer of their own together with those strokes.
  void _paintMarkers(Canvas canvas, Size size) {
    final meshes = this.meshes;
    final meshRenderer = this.meshRenderer;
    if (meshes == null) return;
    final liveMarkers = live?.markers() ?? const <Stroke>[];
    if (liveMarkers.isEmpty || meshRenderer == null) {
      meshes.paintMarkers(canvas);
      return;
    }
    // Each colour keeps its place in the drawing order (a colour new to the page goes on top,
    // where it is after pen-up too); colours being drawn go into a layer at that place.
    final liveColors = {for (final s in liveMarkers) s.color.toARGB32()};
    final order = [...meshes.markerColors, ...liveColors.where((c) => !meshes.markerColors.contains(c))];
    for (final color in order) {
      if (!liveColors.contains(color)) {
        meshes.paintMarkersSeeThrough(canvas, color);
        continue;
      }
      canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, Stroke.markerOpacity));
      meshes.paintMarkersSolid(canvas, color);
      for (final stroke in liveMarkers) {
        if (stroke.color.toARGB32() == color) meshRenderer.paintStroke(canvas, stroke, docID);
      }
      canvas.restore();
    }
  }

  bool _touchesErased(Tile tile) => erasedStrokes.any(tile.checkIfStrokeInRect);

  void _drawTileImage(Canvas canvas, Tile tile, ui.Image image) {
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      tile.rect,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  /// Dart renderer: background (line pattern) of every tile. Tiles touched by an erased stroke are
  /// cleared to the page colour first.
  void _paintTileBackgrounds(Canvas canvas) {
    for (final row in tiles) {
      for (final tile in row) {
        final background = tile.backgroundImage;
        if (background != null) _drawTileImage(canvas, tile, background);

        if (_touchesErased(tile)) {
          canvas.drawRect(tile.rect, Paint()..color = page.pageColor);
          if (background != null) _drawTileImage(canvas, tile, background);
        }
      }
    }
  }

  /// The page's background image, then its images (except the selected ones), each rotated about
  /// its centre.
  void _paintImages(Canvas canvas) {
    final background = page.backgroundImage;
    if (background != null) _drawImage(canvas, background);
    for (final image in page.images) {
      if (hiddenImageIDs.contains(image.imageID)) continue;
      _drawImage(canvas, image);
    }
  }

  /// The text boxes that are laid out; the others are laid out over the next frames
  /// ([TextLayouts], which repaints this page then). Timed in BN_MEASURE builds.
  void _paintTexts(Canvas canvas) {
    if (page.texts.isEmpty) return;
    final start = PerfLog.enabled ? PerfLog.now() : 0.0;
    var waiting = 0;
    for (final text in page.texts) {
      if (hiddenTextIDs.contains(text.textID)) continue;
      if (TextLayouts.instance.ready(text)) {
        text.paint(canvas);
      } else {
        waiting++;
      }
    }
    if (PerfLog.enabled) {
      PerfLog.log('page ${page.pageID} texts: ${page.texts.length - waiting} of ${page.texts.length} boxes painted '
          'in ${(PerfLog.now() - start).toStringAsFixed(2)} ms');
    }
  }

  /// Dart renderer: ink of every tile, except tiles touched by an erased stroke. Returns the IDs of
  /// the other strokes in those skipped tiles; they are drawn directly instead.
  Set<int> _paintTileInk(Canvas canvas) {
    final erasedIDs = {for (final s in erasedStrokes) s.strokeID};
    final redrawIDs = <int>{};

    for (final row in tiles) {
      for (final tile in row) {
        if (_touchesErased(tile)) {
          if (debugMode) canvas.drawRect(tile.rect, Paint()..color = Colors.red.withValues(alpha: 0.4));
          for (final piece in tile.aStrokes) {
            if (!erasedIDs.contains(piece.strokeID)) redrawIDs.add(piece.strokeID);
          }
        } else {
          final image = tile.image;
          if (image != null) _drawTileImage(canvas, tile, image);
        }

        if (debugMode) {
          final border = Paint()..color = Colors.purpleAccent..style = PaintingStyle.stroke..strokeWidth = 0.3;
          canvas.drawRect(tile.rect, border);
        }
      }
    }
    return redrawIDs;
  }

  @override
  bool shouldRepaint(covariant PagePainter oldDelegate) =>
      !identical(page, oldDelegate.page) ||
      !identical(tiles, oldDelegate.tiles) ||
      tilesVersion != oldDelegate.tilesVersion ||
      !identical(meshes, oldDelegate.meshes) ||
      !identical(pdf, oldDelegate.pdf) ||
      debugMode != oldDelegate.debugMode ||
      !_sameStrokes(_liveMarkers, oldDelegate._liveMarkers) ||
      !setEquals(hiddenImageIDs, oldDelegate.hiddenImageIDs) ||
      !setEquals(hiddenTextIDs, oldDelegate.hiddenTextIDs) ||
      !_sameStrokes(erasedStrokes, oldDelegate.erasedStrokes);

  static bool _sameStrokes(List<Stroke> a, List<Stroke> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}


/// Paints [LiveStrokes] above the page: strokes being drawn, pending committed strokes and a moved
/// selection (as meshes with the mesh renderer, the same geometry as the page, so pen-up shows no
/// change), then the laser. Repaints when [live] reports a change.
class LivePainter extends CustomPainter {
  final LiveStrokes live;
  /// Draws the strokes as meshes when set (mesh renderer), else with the Dart path.
  final MeshPageRenderer? meshRenderer;
  /// Document of the page (the mesh renderer's detail level is per document).
  final int docID;

  LivePainter({required this.live, this.meshRenderer, required this.docID})
      : super(repaint: Listenable.merge([live, if (meshRenderer != null) PencilGrain.instance, DecodedImages.instance]));

  @override
  void paint(Canvas canvas, Size size) {
    PerfLog.count('live paint');
    final selection = live.selection();
    if (selection != null) _paintSelection(canvas, selection);
    final strokes = live.active();
    final meshRenderer = this.meshRenderer;
    if (meshRenderer != null) {
      for (final stroke in strokes) {
        if (stroke.isMarker) continue; // drawn by the page layer, under the ink (PagePainter)
        meshRenderer.paintStroke(canvas, stroke, docID);
      }
    } else {
      drawStrokes(canvas, strokes, 1, 0);
    }
    _paintLaser(canvas, live.laser());
    final curve = live.curve();
    if (curve != null) _paintCurveHandles(canvas, curve);
  }

  static const _handleColor = Color(0xFF2196F3);

  /// Handles of an open line tool curve (ET-03), sized in mm like the selection's: end points as
  /// dots, amplitude and period as rings (with the line's axis as a guide), spacing as a square.
  void _paintCurveHandles(Canvas canvas, LineCurve curve) {
    final fill = Paint()..color = _handleColor;
    final ring = Paint()
      ..color = _handleColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4;
    final handles = curve.handles();
    if (handles.containsKey(CurveHandle.period)) {
      canvas.drawLine(curve.start, curve.end, Paint()
        ..color = _handleColor.withValues(alpha: 0.4)
        ..strokeWidth = 0.2);
    }
    handles.forEach((handle, at) {
      switch (handle) {
        case CurveHandle.start:
        case CurveHandle.end:
          canvas.drawCircle(at, 1.2, fill);
        case CurveHandle.amplitude:
        case CurveHandle.period:
          canvas.drawCircle(at, 1.2, ring);
        case CurveHandle.spacing:
          canvas.drawRect(Rect.fromCenter(center: at, width: 2, height: 2), fill);
        case CurveHandle.body:
          break;
      }
    });
  }

  /// Laser strokes (R10-04): the coloured stroke with a white core of half the width, as meshes
  /// with the mesh renderer (Dart path with the classic one). Both are drawn opaque; a fading
  /// stroke goes into a layer of its opacity, and a fading core into a nested layer, so
  /// overlapping triangles or segments never show as darker spots, and the core blends into the
  /// colour below as it fades.
  void _paintLaser(Canvas canvas, List<LaserTrace> traces) {
    for (final trace in traces) {
      if (trace.opacity <= 0) continue;
      final stroke = trace.stroke;
      final bounds = _laserBounds(stroke);
      if (trace.opacity < 1) canvas.saveLayer(bounds, _layerPaint(trace.opacity));
      _paintOpaque(canvas, stroke);
      if (trace.coreOpacity > 0) {
        if (trace.coreOpacity < 1) canvas.saveLayer(bounds, _layerPaint(trace.coreOpacity));
        _paintOpaque(canvas, _laserCore(stroke));
        if (trace.coreOpacity < 1) canvas.restore();
      }
      if (trace.opacity < 1) canvas.restore();
    }
  }

  /// The selection (R10-03): images at their current place, then the strokes through the
  /// selection's matrix, over their highlight. The highlight copies are drawn opaque into one
  /// layer of [highlightOpacity], so overlapping copies don't add up.
  void _paintSelection(Canvas canvas, LiveSelection selection) {
    for (final image in selection.images) {
      _drawImage(canvas, image);
    }
    if (selection.strokes.isEmpty && selection.texts.isEmpty) return;
    canvas.save();
    canvas.transform(selection.transform.storage);
    for (final text in selection.texts) {
      text.paint(canvas);
    }
    final highlight = selection.highlight;
    if (highlight != null) {
      canvas.saveLayer(null, _layerPaint(highlightOpacity));
      for (final stroke in selection.strokes) {
        _paintOpaque(canvas, _highlightOf(stroke, highlight));
      }
      canvas.restore();
    }
    // Selected markers: see-through as a group (they are above the ink while selected).
    final markers = [for (final s in selection.strokes) if (s.isMarker) s];
    if (markers.isNotEmpty && meshRenderer != null) {
      canvas.saveLayer(null, _layerPaint(Stroke.markerOpacity));
      for (final stroke in markers) {
        _paintOpaque(canvas, stroke);
      }
      canvas.restore();
    }
    for (final stroke in selection.strokes) {
      if (stroke.isMarker && meshRenderer != null) continue;
      _paintOpaque(canvas, stroke);
    }
    canvas.restore();
  }

  static const highlightOpacity = 0.45;
  /// The highlight is this much wider than the stroke on each side (mm).
  static const highlightMargin = 0.6;

  /// A wider copy of [stroke] in [color], kept per stroke so its mesh stays cached.
  static final Expando<Stroke> _highlights = Expando();

  static Stroke _highlightOf(Stroke stroke, Color color) {
    final opaque = color.withValues(alpha: 1);
    final cached = _highlights[stroke];
    if (cached != null && cached.color == opaque) return cached;
    final copy = Stroke(
      color: opaque,
      width: -1,
      kind: stroke.kind,
      points: [for (final p in stroke.points) PointModel(pos: p.pos, width: p.width + 2 * highlightMargin)],
    );
    _highlights[stroke] = copy;
    return copy;
  }

  void _paintOpaque(Canvas canvas, Stroke stroke) {
    final meshRenderer = this.meshRenderer;
    if (meshRenderer != null) {
      meshRenderer.paintStroke(canvas, stroke, docID);
    } else {
      drawStrokes(canvas, [stroke], 1, 0);
    }
  }

  static Paint _layerPaint(double opacity) => Paint()..color = Color.fromRGBO(0, 0, 0, opacity);

  static Rect _laserBounds(Stroke stroke) {
    var left = double.infinity, top = double.infinity, right = -double.infinity, bottom = -double.infinity;
    var width = 0.0;
    for (final p in stroke.points) {
      if (p.pos.dx < left) left = p.pos.dx;
      if (p.pos.dx > right) right = p.pos.dx;
      if (p.pos.dy < top) top = p.pos.dy;
      if (p.pos.dy > bottom) bottom = p.pos.dy;
      if (p.width > width) width = p.width;
    }
    return Rect.fromLTRB(left, top, right, bottom).inflate(width);
  }

  /// The white core of a laser stroke, kept per stroke (so its mesh stays cached) and rebuilt only
  /// when the stroke changed (points are appended or removed at the start, or the last one moved).
  static final Expando<({int signature, Stroke core})> _cores = Expando();

  static Stroke _laserCore(Stroke stroke) {
    final last = stroke.points.last;
    // trail mode removes points at the start, so the first point is part of it too
    final signature = Object.hash(stroke.points.length, stroke.points.first.pos, last.pos, last.width);
    final cached = _cores[stroke];
    if (cached != null && cached.signature == signature) return cached.core;
    final core = Stroke(
      color: Colors.white,
      width: -1,
      kind: stroke.kind,
      points: [for (final point in stroke.points) PointModel(pos: point.pos, width: point.width / 2)],
    );
    _cores[stroke] = (signature: signature, core: core);
    return core;
  }

  /// A rebuild of the page widget (tool actions other than drawing) may have replaced the lists.
  @override
  bool shouldRepaint(covariant LivePainter oldDelegate) => true;
}
