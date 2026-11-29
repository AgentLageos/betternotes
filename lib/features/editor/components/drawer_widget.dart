
import 'dart:ui' as ui;

import 'package:betternotes/core/utils/draw_strokes.dart';
import 'package:flutter/material.dart';

import 'package:betternotes/features/editor/models/page/stroke.dart';
import 'package:betternotes/features/editor/models/page/point.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/global_providers.dart';
import '../models/page/image_model.dart';
import '../models/page/page_model.dart';
import '../models/page/tile.dart';
import '../rendering/page_tiles.dart';
import '../rendering/mesh_page_renderer.dart';
import 'package:betternotes/core/utils/color_channels.dart';


class DrawerWidget extends ConsumerStatefulWidget {
  final int pageID;
  final int docID;
  final List<Stroke> activeStrokes;
  final List<Stroke> erasedStrokes;
  final List<Stroke> laserStrokes;

  const DrawerWidget({
    super.key,
    required this.pageID,
    required this.docID,
    required this.activeStrokes,
    required this.erasedStrokes,
    required this.laserStrokes,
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
    final activeStrokes = widget.activeStrokes;
    final erasedStrokes = widget.erasedStrokes;
    final laserStrokes = widget.laserStrokes;

    final page = ref.watch(documentProvider(docID).select((doc) => doc.pages.where((p) => p.pageID == pageID).firstOrNull));

    if (page == null) {
      return const SizedBox();
    }

    // The page widget keeps committed strokes in activeStrokes until the renderer shows them
    // (PageRenderer.updateStrokes completes), so no extra frames of the old strokes are needed.

    if (meshRenderer != null) _updateHidden(erasedStrokes);
    final meshes = meshRenderer?.meshes(pageKey);
    final tiles = meshRenderer != null
        ? const <List<Tile>>[]
        : ref.watch(pageTilesProvider.select((m) => m[pageKey]))?.grid ?? const <List<Tile>>[];

    return ClipRect(
      child: CustomPaint(
        size: Size(page.pageWidth, page.pageHeight),
        painter: ActivePainter(
          tiles: tiles,
          meshes: meshes,
          meshRenderer: meshRenderer,
          docID: docID,
          activeStrokes: activeStrokes,
          erasedStrokes: erasedStrokes,
          page: page,
          images: page.images,
          debugMode: debugMode,
          laserStrokes: laserStrokes,
          backgroundImage: page.backgroundImage,
        ),
      ),
    );
  }
}


/// Paints one page: background, images, ink and the strokes being drawn, erased or moved.
///
/// Two renderers share this painter (D21): with the mesh renderer [meshes] holds the page and
/// [tiles] is empty; with the classic Dart renderer [meshes] is null and the page comes from the
/// raster [tiles]. Strokes in [erasedStrokes] must not show: the mesh renderer hides them in Rust
/// (`DrawerWidgetState._updateHidden`), the Dart renderer skips the tiles they touch and redraws
/// those tiles' other strokes directly.
class ActivePainter extends CustomPainter {
  /// Raster tiles of the Dart renderer (empty with the mesh renderer).
  final List<List<Tile>> tiles;
  /// Meshes of the mesh renderer (null otherwise); repaints when new ones arrive.
  final PageMeshes? meshes;
  /// Draws active strokes as meshes (same geometry as [meshes]) when set.
  final MeshPageRenderer? meshRenderer;
  /// Document of the page (the mesh renderer's detail level is per document).
  final int docID;
  final List<Stroke> erasedStrokes;
  final List<Stroke> activeStrokes;
  final PageModel page;
  final List<ImageModel> images;
  final ImageModel? backgroundImage;
  final bool debugMode;
  final List<Stroke> laserStrokes;

  ActivePainter({
    required this.tiles,
    this.meshes,
    this.meshRenderer,
    required this.docID,
    required this.activeStrokes,
    required this.page,
    required this.images,
    required this.debugMode,
    required this.erasedStrokes,
    required this.laserStrokes,
    required this.backgroundImage,
  }) : super(repaint: meshes);

  @override
  void paint(Canvas canvas, Size size) {
    meshes?.paintBackground(canvas);              //background (line pattern)
    _paintTileBackgrounds(canvas);
    _paintImages(canvas);                         //images lie between background and ink
    meshes?.paintInk(canvas);                     //ink
    final redrawIDs = _paintTileInk(canvas);

    final strokes = page.strokes.where((s) => redrawIDs.contains(s.strokeID)).toList()
      ..addAll(activeStrokes);
    final meshRenderer = this.meshRenderer;
    if (meshRenderer != null) {
      for (final stroke in strokes) {
        meshRenderer.paintStroke(canvas, stroke, docID);
      }
    } else {
      drawStrokes(canvas, strokes, 1, 0);
    }

    _paintLaser(canvas);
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

  /// The page's background image, then its images, each rotated about its centre.
  void _paintImages(Canvas canvas) {
    final paint = Paint();

    void drawRotated(ui.Image image, Offset position, double width, double height, double rotation) {
      final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
      final dst = Rect.fromPoints(position, position + Offset(width, height));
      final center = dst.center;
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(rotation);
      canvas.translate(-center.dx, -center.dy);
      canvas.drawImageRect(image, src, dst, paint);
      canvas.restore();
    }

    final background = backgroundImage;
    final backgroundPixels = background?.image;
    if (background != null && backgroundPixels != null) {
      drawRotated(backgroundPixels, background.position, background.width, background.height, background.rotation);
    }
    for (final image in images) {
      drawRotated(image.image, image.position, image.width, image.height, image.rotation);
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

  /// Laser strokes (still drawn by the Dart path with both renderers, R10-04): the coloured stroke
  /// with a white core of half the width.
  void _paintLaser(Canvas canvas) {
    if (laserStrokes.isEmpty) return;

    final laserCores = [
      for (final laser in laserStrokes)
        Stroke(
          color: Colors.white.withAlpha(laser.color.alpha8),
          width: -1,
          points: [for (final point in laser.points) PointModel(pos: point.pos, width: point.width / 2)],
        ),
    ];

    drawStrokes(canvas, laserStrokes, 1, 0);
    drawStrokes(canvas, laserCores, 1, 0);
  }

  @override
  bool shouldRepaint(covariant ActivePainter oldDelegate) {
    return false;
  }
}
