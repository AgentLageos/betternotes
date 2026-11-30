import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/toolbar_layout.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/settings/components/toolbar_customize_page.dart';
import 'package:frognotes/l10n/app_localizations.dart';

/// Editor setup without the config file.
class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [
        EditorSetup(
          selectorPools: [0, 1, 2, 3],
          tools: [PenTool(), EraserTool()],
          widths: [0.4, 1.2],
          colors: [Colors.black, Colors.blue, Colors.red],
        ),
      ];

  @override
  Future<void> saveToJson() async {}
}

void main() {
  late ProviderContainer container;

  EditorSetup current() => container.read(editorSetupProvider)[0];

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(overrides: [editorSetupProvider.overrideWith(_TestEditorSetup.new)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ToolbarCustomizePage(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Long-presses [from], then drags to [to] in small steps and drops.
  Future<void> longPressDrag(WidgetTester tester, Offset from, Offset to) async {
    final g = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    const steps = 12;
    for (var i = 1; i <= steps; i++) {
      await g.moveTo(Offset.lerp(from, to, i / steps)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  Future<void> drag(WidgetTester tester, Offset from, Offset to) async {
    final g = await tester.startGesture(from);
    const steps = 12;
    for (var i = 1; i <= steps; i++) {
      await g.moveTo(Offset.lerp(from, to, i / steps)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  Offset trash(WidgetTester tester) => tester.getCenter(find.text('Drop here to remove'));

  testWidgets('tap the palette adds a color and a tool', (tester) async {
    await pumpPage(tester);
    await tester.tap(find.text('Color'));
    await tester.pumpAndSettle();
    expect(current().colors.length, 4);

    await tester.tap(find.text('Laser'));
    await tester.pumpAndSettle();
    expect(current().tools.length, 3);
  });

  testWidgets('× badge removes an item, but never the last one', (tester) async {
    await pumpPage(tester);
    expect(find.byIcon(Icons.close), findsWidgets);
    final before = current().widths.length;
    // Badges in tree order: Tools ×, 2 tools, Widths ×, then the first width.
    final widthBadge = find.byIcon(Icons.close).at(4);
    await tester.tap(widthBadge);
    await tester.pumpAndSettle();
    expect(current().widths.length, before - 1);
    // One width left: it has no badge any more (4 sections + 2 tools + 3 colors).
    expect(find.byIcon(Icons.close), findsNWidgets(4 + 2 + 3));
  });

  testWidgets('long-press drag moves a color within its section', (tester) async {
    await pumpPage(tester);
    final colorDots = find.byWidgetPredicate((w) =>
        w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == Colors.black &&
        (w.decoration as BoxDecoration).shape == BoxShape.circle);
    expect(colorDots, findsOneWidget);
    final redDot = find.byWidgetPredicate((w) =>
        w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == Colors.red);
    final from = tester.getCenter(colorDots);
    final to = tester.getCenter(redDot) + const Offset(20, 0); // right half of red: after it
    await longPressDrag(tester, from, to);
    expect(current().colors, [Colors.blue, Colors.red, Colors.black]);
    expect(current().colors[current().colorIndex], Colors.black, reason: 'selection follows the item');
  });

  testWidgets('drag an item onto the trash removes it', (tester) async {
    await pumpPage(tester);
    final blue = find.byWidgetPredicate((w) =>
        w is Container && w.decoration is BoxDecoration && (w.decoration as BoxDecoration).color == Colors.blue);
    await longPressDrag(tester, tester.getCenter(blue), trash(tester));
    expect(current().colors, [Colors.black, Colors.red]);
  });

  testWidgets('drag a section by its header to the front', (tester) async {
    await pumpPage(tester);
    final colorsHeader = tester.getCenter(find.text('Colors').first);
    final toolsHeader = tester.getTopLeft(find.text('Tools').first);
    await drag(tester, colorsHeader, toolsHeader + const Offset(-10, 10));
    expect(current().selectorPools, [ToolbarSection.colors, 0, 1, 3]);
  });

  testWidgets('section to the trash hides it, palette brings it back', (tester) async {
    await pumpPage(tester);
    await drag(tester, tester.getCenter(find.text('Undo/Redo').first), trash(tester));
    expect(current().selectorPools, [0, 1, 2]);
    await tester.tap(find.text('Undo/Redo'));
    await tester.pumpAndSettle();
    expect(current().selectorPools, [0, 1, 2, 3]);
  });

  testWidgets('dragging a palette entry into a section inserts there', (tester) async {
    await pumpPage(tester);
    final firstWidth = find.byWidgetPredicate((w) => w.runtimeType.toString() == 'StrokeWidthDot').first;
    final to = tester.getCenter(firstWidth) - const Offset(15, 0); // left half: before it
    await drag(tester, tester.getCenter(find.text('Width')), to);
    expect(current().widths.length, 3);
    expect(current().widths.first, current().widths.reduce((a, b) => a > b ? a : b),
        reason: 'new (thickest) width inserted at the front');
  });

  testWidgets('resize handle changes the section widths', (tester) async {
    await pumpPage(tester);
    final before = current().sectionFractions;
    final y = tester.getCenter(find.text('Widths').first).dy + 30;
    final g = await tester.startGesture(Offset(_handleX(tester), y));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(current().sectionFractions[0], greaterThan(before[0]));
  });
}

/// X of the first resize handle (between the first two sections).
double _handleX(WidgetTester tester) {
  final regions = find.byWidgetPredicate((w) => w is MouseRegion && w.cursor == SystemMouseCursors.resizeColumn);
  return tester.getCenter(regions.first).dx;
}
