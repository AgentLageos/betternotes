/// Where a document was last looked at: zoom and the point at the centre of the editor, stored in
/// the `.bnf` metadata (`view`) so a document reopens where it was left.
///
/// The point is in document coordinates (mm), independent of the screen: [x] is the distance from
/// the pages' centre line, [y] the distance from the top of the first page's frame. A different
/// screen size or orientation shows the same spot, centred.
class DocumentView {
  const DocumentView({required this.zoom, required this.x, required this.y});

  /// Gap above and below each page in the editor (mm, `PageWidgetFrame` padding).
  static const double pageGap = 12;

  final double zoom;
  final double x;
  final double y;

  Map<String, dynamic> toJson() => {'zoom': zoom, 'x': x, 'y': y};

  /// Null for a missing or invalid entry.
  static DocumentView? fromJson(Object? json) {
    if (json is! Map) return null;
    final zoom = json['zoom'], x = json['x'], y = json['y'];
    if (zoom is! num || x is! num || y is! num || zoom <= 0 || !zoom.isFinite || !x.isFinite || !y.isFinite) return null;
    return DocumentView(zoom: zoom.toDouble(), x: x.toDouble(), y: y.toDouble());
  }

  @override
  bool operator ==(Object other) => other is DocumentView && other.zoom == zoom && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(zoom, x, y);
}
