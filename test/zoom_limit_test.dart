import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/features/editor/editor_screen.dart';

/// Zooming out is limited to a sensible size; only debug mode allows the tiny overview.
void main() {
  test('zoom-out limit', () {
    // Landscape tablet, A4: half of fit height (two pages above each other).
    expect(editorZoomOutLimit(const Size(1280, 800), 210, 297, debugMode: false), closeTo(0.5 * 800 / 297, 1e-9));
    // Portrait: 40 % of fit width.
    expect(editorZoomOutLimit(const Size(800, 1280), 210, 297, debugMode: false), closeTo(0.4 * 800 / 210, 1e-9));
    expect(editorZoomOutLimit(const Size(1280, 800), 210, 297, debugMode: true), editorDevMinScale);
    // Never below the debug limit (a huge page).
    expect(editorZoomOutLimit(const Size(400, 400), 5000, 5000, debugMode: false), editorDevMinScale);
  });
}
