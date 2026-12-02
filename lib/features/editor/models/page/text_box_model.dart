import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

import 'package:frognotes/core/utils/perf_log.dart';
import 'package:frognotes/core/utils/id_generator.dart';

/// A text box on a page (typed text). Immutable (D1): changes produce a new model via [copyWith].
///
/// All sizes are page units (mm). The box has a fixed [width]; the text wraps inside it and its
/// height follows from the text ([size]). It is rotated by [rotation] about its top-left corner
/// ([position]).
///
/// The laid-out text is made once per model on first use ([painter]) and reused for every paint,
/// so a page repaint only draws the finished paragraphs. Pages lay out their boxes through
/// [TextLayouts], a few per frame.
class TextBoxModel {
  final int textID;
  final Offset position;
  final double width;
  final double rotation;
  final String text;

  /// Font size in mm (see [pointsToMm]).
  final double fontSize;
  final Color color;

  TextBoxModel({
    required this.position,
    required this.width,
    required this.text,
    required this.fontSize,
    required this.color,
    this.rotation = 0,
    int? textID,
  }) : textID = textID ?? IdGenerator.next();

  /// Line height as a multiple of the font size.
  static const double lineHeight = 1.25;

  /// Smallest width of a box (mm).
  static const double minWidth = 10;

  /// mm per typographic point (1/72 inch).
  static const double mmPerPoint = 25.4 / 72;

  static double pointsToMm(double points) => points * mmPerPoint;

  /// The style the text is drawn with; the editor's text field uses the same one, so the text
  /// doesn't move when editing ends. It inherits nothing: a text field would otherwise take the
  /// theme's letter spacing (0.5 px, which at page scale is 0.5 mm) and font weight.
  static TextStyle style(double fontSize, Color color) =>
      TextStyle(inherit: false, fontSize: fontSize, color: color, height: lineHeight, textBaseline: TextBaseline.alphabetic);

  TextBoxModel copyWith({
    Offset? position,
    double? width,
    double? rotation,
    String? text,
    double? fontSize,
    Color? color,
    int? textID,
  }) =>
      TextBoxModel(
        position: position ?? this.position,
        width: width ?? this.width,
        rotation: rotation ?? this.rotation,
        text: text ?? this.text,
        fontSize: fontSize ?? this.fontSize,
        color: color ?? this.color,
        textID: textID ?? this.textID,
      );

  /// A copy with a new ID (copy and paste).
  TextBoxModel copy() => copyWith(textID: IdGenerator.next());

  TextPainter? _painter;

  /// The laid-out text, made on first use.
  TextPainter get painter => _painter ??= TextPainter(
        text: TextSpan(text: text, style: style(fontSize, color)),
        textDirection: TextDirection.ltr,
      )..layout(minWidth: width, maxWidth: width);

  bool get isLaidOut => _painter != null;

  /// Width and height of the box (at least one line high, also when empty).
  Size get size => Size(width, max(painter.height, fontSize * lineHeight));

  /// The corners of the box on the page (top-left, top-right, bottom-right, bottom-left).
  List<Offset> get corners {
    final s = size;
    final c = cos(rotation), sn = sin(rotation);
    Offset turn(double x, double y) => position + Offset(x * c - y * sn, x * sn + y * c);
    return [turn(0, 0), turn(s.width, 0), turn(s.width, s.height), turn(0, s.height)];
  }

  /// Axis-aligned bounds of [corners].
  Rect get bounds {
    final points = corners;
    var r = Rect.fromPoints(points[0], points[0]);
    for (final p in points.skip(1)) {
      r = r.expandToInclude(Rect.fromPoints(p, p));
    }
    return r;
  }

  /// [point] (page coordinates) in the box's own coordinates (origin at its top-left corner).
  Offset toLocal(Offset point) {
    final d = point - position;
    final c = cos(rotation), sn = sin(rotation);
    return Offset(d.dx * c + d.dy * sn, -d.dx * sn + d.dy * c);
  }

  /// True if [point] lies inside the box, or within [slop] mm of it.
  bool contains(Offset point, {double slop = 0}) {
    final local = toLocal(point);
    final s = size;
    return local.dx >= -slop && local.dy >= -slop && local.dx <= s.width + slop && local.dy <= s.height + slop;
  }

  void paint(Canvas canvas) {
    canvas.save();
    canvas.translate(position.dx, position.dy);
    if (rotation != 0) canvas.rotate(rotation);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  /// Encodes the box for a page record: u64 ID, f64 x, y, width, rotation, font size, u32 colour
  /// (ARGB), u32 byte length and the text as UTF-8.
  Uint8List encode() {
    final utf8Text = utf8.encode(text);
    final data = ByteData(56 + utf8Text.length)
      ..setUint64(0, textID, Endian.little)
      ..setFloat64(8, position.dx, Endian.little)
      ..setFloat64(16, position.dy, Endian.little)
      ..setFloat64(24, width, Endian.little)
      ..setFloat64(32, rotation, Endian.little)
      ..setFloat64(40, fontSize, Endian.little)
      ..setUint32(48, color.toARGB32(), Endian.little)
      ..setUint32(52, utf8Text.length, Endian.little);
    final bytes = data.buffer.asUint8List();
    bytes.setRange(56, bytes.length, utf8Text);
    return bytes;
  }

  /// Decodes a box encoded by [encode] at [offset] of [data]; returns it and the offset after it.
  static (TextBoxModel, int) decode(ByteData data, int offset) {
    final length = data.getUint32(offset + 52, Endian.little);
    final text = utf8.decode(Uint8List.sublistView(data, offset + 56, offset + 56 + length));
    final box = TextBoxModel(
      textID: data.getUint64(offset, Endian.little),
      position: Offset(data.getFloat64(offset + 8, Endian.little), data.getFloat64(offset + 16, Endian.little)),
      width: data.getFloat64(offset + 24, Endian.little),
      rotation: data.getFloat64(offset + 32, Endian.little),
      fontSize: data.getFloat64(offset + 40, Endian.little),
      color: Color(data.getUint32(offset + 48, Endian.little)),
      text: text,
    );
    return (box, offset + 56 + length);
  }
}

/// Lays out text boxes for painting within a time budget per frame (measured on the tablet: the
/// first layout of a typed page takes 6–13 ms on the UI thread, in the frame the page enters the
/// loaded window, which dropped 1–2 frames per page change).
///
/// [ready] lays out a box at once while this frame's budget lasts; after that it returns false,
/// the painter skips the box, and listeners are notified in the next frame, which lays out the
/// next boxes. A page entering the window is still off screen, so its text is complete before it
/// shows.
class TextLayouts extends ChangeNotifier {
  TextLayouts._();

  static final TextLayouts instance = TextLayouts._();

  /// Layout time allowed per frame (ms).
  static double budget = 2;

  int? _frame;
  double _used = 0;
  bool _notifyScheduled = false;
  int _frameCounter = 0;
  bool _counting = false;

  /// True if [box] is laid out (now or before) and can be painted.
  bool ready(TextBoxModel box) {
    if (box.isLaidOut) return true;
    final frame = _currentFrame();
    if (frame != _frame) {
      _frame = frame;
      _used = 0;
    }
    if (_used >= budget) {
      _scheduleNotify();
      return false;
    }
    final start = PerfLog.now();
    box.painter;
    _used += PerfLog.now() - start;
    return true;
  }

  /// Number of the frame being produced (counted in post-frame callbacks).
  int _currentFrame() {
    if (!_counting) {
      _counting = true;
      SchedulerBinding.instance.addPostFrameCallback(_countFrame);
    }
    return _frameCounter;
  }

  void _countFrame(Duration _) {
    _frameCounter++;
    _counting = false;
  }

  void _scheduleNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      notifyListeners();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }
}
