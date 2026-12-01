import 'dart:io';

import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/core/providers/platform_notifier.dart';
import 'package:frognotes/core/utils/pref_keys.dart';
import 'package:frognotes/features/file_manager/file_manager_screen.dart';
import 'package:frognotes/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// ROADMAP T-03: the app starts like `main()` does (startup config, provider overrides, [MyApp])
/// and the file manager lists the files of its directory. Without the Rust library: `MyApp`
/// doesn't need it until the mesh renderer is used.
void main() {
  late Directory home;

  setUp(() async => home = await Directory.systemTemp.createTemp('app_smoke_test'));
  tearDown(() async => home.delete(recursive: true));

  testWidgets('app starts and the file manager lists the files', (tester) async {
    final notes = p.join(home.path, 'frognotes');
    SharedPreferences.setMockInitialValues({PrefKeys.homeDirectory: home.path});

    late StartupConfig config;
    await tester.runAsync(() async {
      config = await loadStartupConfig();
      await File(p.join(notes, 'first.bnf')).writeAsBytes([0]);
      await File(p.join(notes, 'second.bnf')).writeAsBytes([0]);
      await Directory(p.join(notes, 'folder')).create();
    });
    expect(config.homeDir, home.path);
    expect(config.currentDir, notes);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        platformProvider.overrideWith(() => PlatformSettingsNotifier(config.homeDir, config.currentDir)),
      ],
      child: const MyApp(),
    ));
    // The file manager reads its directory after the first frame; settings load from files.
    for (var i = 0; i < 20 && find.text('first.bnf').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    expect(find.byType(FileManager), findsOneWidget);
    expect(find.text('first.bnf'), findsOneWidget);
    expect(find.text('second.bnf'), findsOneWidget);
    expect(find.text('folder'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a file manager tab shows files added in another tab when it becomes active', (tester) async {
    final notes = p.join(home.path, 'frognotes');
    SharedPreferences.setMockInitialValues({PrefKeys.homeDirectory: home.path});
    late StartupConfig config;
    await tester.runAsync(() async {
      config = await loadStartupConfig();
      await File(p.join(notes, 'first.bnf')).writeAsBytes([0]);
    });
    final container = ProviderContainer(overrides: [
      platformProvider.overrideWith(() => PlatformSettingsNotifier(config.homeDir, config.currentDir)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MyApp()));
    Future<void> settle(String text) async {
      for (var i = 0; i < 20 && find.text(text).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }
    await settle('first.bnf');

    final first = container.read(tabsProvider).activeID;
    container.read(tabsProvider.notifier).addFileManagerTab();
    await tester.pump();
    await settle('first.bnf');
    // Another tab (or an import there) adds a file; the first tab still has the old list.
    await tester.runAsync(() => File(p.join(notes, 'second.bnf')).writeAsBytes([0]));

    container.read(tabsProvider.notifier).activate(first);
    await tester.pump();
    await settle('second.bnf');
    expect(find.text('second.bnf'), findsOneWidget);       //only the active tab is onstage
    expect(tester.takeException(), isNull);
  });
}
