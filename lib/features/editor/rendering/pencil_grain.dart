import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// The pencil's graphite grain (ET-04): a tileable noise texture fixed to the page, one image per
/// pencil colour, made on first use and cached.
///
/// The texture is already in the pencil's colour (its alpha is the grain). A white texture turned
/// into the colour with a `ColorFilter` cost frames per draw call on the tablet (benchmark
/// 2026-11-29: 449 vs 272 frames over budget with 6 pencil pages; the pre-coloured texture was as
/// fast as plain pencil).
///
/// Notifies when a texture became ready, so pages drawn without it (plain colour) repaint.
class PencilGrain extends ChangeNotifier {
  PencilGrain._();

  static final PencilGrain instance = PencilGrain._();

  /// Texture size in pixels and how much page it covers (mm).
  static const int size = 256;
  static const double tileMm = 6;

  final Map<int, ui.Image> _images = {};
  final Map<int, ImageShader> _shaders = {};
  final Set<int> _pending = {};
  Uint8List? _alpha;

  /// The grain shader for [color] (0xAARRGGBB), or null while it is being made (draw plain then).
  ImageShader? shaderFor(int color) {
    final rgb = color | 0xFF000000;
    final shader = _shaders[rgb];
    if (shader != null) return shader;
    if (_pending.add(rgb)) unawaited(_make(rgb));
    return null;
  }

  Future<void> _make(int rgb) async {
    final alpha = _alpha ??= _grainAlpha();
    final px = Uint8List(size * size * 4);
    final r = (rgb >> 16) & 0xFF, g = (rgb >> 8) & 0xFF, b = rgb & 0xFF;
    for (var i = 0; i < size * size; i++) {
      px[i * 4] = r;
      px[i * 4 + 1] = g;
      px[i * 4 + 2] = b;
      px[i * 4 + 3] = alpha[i];
    }
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(px, size, size, ui.PixelFormat.rgba8888, completer.complete);
    final image = await completer.future;
    _images[rgb] = image;
    _shaders[rgb] = ImageShader(image, TileMode.repeated, TileMode.repeated,
        Matrix4Storage.scale(tileMm / size), filterQuality: FilterQuality.medium);
    _pending.remove(rgb);
    notifyListeners();
  }

  /// Smoothed value noise (alpha 0.3..1), slightly longer along x, tileable.
  static Uint8List _grainAlpha() {
    final random = Random(3);
    final raw = List<double>.generate(size * size, (_) => random.nextDouble());
    double at(int x, int y) => raw[(y % size) * size + (x % size)];
    final out = Uint8List(size * size);
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        var v = 0.0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            v += at(x + dx + size, y + dy + size);
          }
        }
        v = ((v / 15 - 0.5) * 3 + 0.5).clamp(0.0, 1.0);
        out[y * size + x] = ((0.3 + 0.7 * v) * 255).round();
      }
    }
    return out;
  }
}

/// A column-major 4×4 scale matrix for [ImageShader].
abstract final class Matrix4Storage {
  static Float64List scale(double s) => Float64List.fromList([s, 0, 0, 0, 0, s, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
}
