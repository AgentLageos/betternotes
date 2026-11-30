import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:frognotes/features/editor/providers/editor_setup_notifier.dart';
import 'package:frognotes/features/settings/components/document_settings.dart';
import 'package:frognotes/features/settings/components/page_preset_editor_page.dart';
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:frognotes/features/settings/providers/settings_notifier.dart';
import 'package:frognotes/l10n/app_localizations.dart';

class _TestSettings extends SettingsNotifier {
  @override
  Settings build() => Settings();
}

class _TestEditorSetup extends EditorSetupNotifier {
  @override
  List<EditorSetup> build() => [EditorSetup()];

  @override
  Future<void> saveToJson() async {}
}

void main() {
  late ProviderContainer container;
  EditorSetup setup() => container.read(editorSetupProvider)[0];

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(overrides: [
      settingsProvider.overrideWith(_TestSettings.new),
      editorSetupProvider.overrideWith(_TestEditorSetup.new),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: home),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('the default page is shown as the blank preset; tapping another preset applies it', (tester) async {
    await pump(tester, const DocumentSettings());
    expect(builtInPagePresets.first.matches(setup().defaultPage), isTrue);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);

    await tester.tap(find.text('Squared cream'));
    await tester.pumpAndSettle();
    final cream = builtInPagePresets.firstWhere((p) => p.id == 'a4_squared_5_cream');
    expect(cream.matches(setup().defaultPage), isTrue);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('a custom preset made in the editor shows up and can be applied', (tester) async {
    final start = builtInPagePresets.first.duplicate('Graph');
    await pump(tester, Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PagePresetEditorPage(initial: start))),
        child: const Text('open'),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Squared'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.crop_landscape));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = setup().pagePresets.single;
    expect(saved.name, 'Graph');
    expect(saved.lines, PageLines.squared);
    expect(saved.width, 297);
    expect(saved.height, 210);

    await pump(tester, const DocumentSettings());
    container.read(editorSetupProvider.notifier).savePagePreset(0, saved);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Graph'));
    await tester.pumpAndSettle();
    expect(saved.matches(setup().defaultPage), isTrue);
  });
}
