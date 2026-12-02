import 'dart:io';

import 'package:flutter/material.dart';
import 'package:frognotes/features/tabs/app_shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:frognotes/l10n/app_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:frognotes/core/utils/pref_keys.dart';
import 'package:frognotes/src/rust/api/info.dart';
import 'package:frognotes/src/rust/frb_generated.dart';

import 'core/backup/backup_notifier.dart' show scaffoldMessengerKey;
import 'core/providers/global_providers.dart';


import 'core/providers/platform_notifier.dart';
import 'package:frognotes/core/utils/native_licenses.dart';





/// Directories the app starts with.
class StartupConfig {
  final String homeDir;
  final String currentDir;

  const StartupConfig({required this.homeDir, required this.currentDir});
}

Future<StartupConfig> loadStartupConfig() async {
  final prefs = await SharedPreferences.getInstance();

  final homeDir = prefs.getString(PrefKeys.homeDirectory)
      ?? (await getApplicationDocumentsDirectory()).path;
  final currentDir = prefs.getString(PrefKeys.currentDirectory)
      ?? p.join(homeDir, 'frognotes');

  await prefs.setString(PrefKeys.homeDirectory, homeDir);
  await prefs.setString(PrefKeys.currentDirectory, currentDir);

  await Directory(homeDir).create(recursive: true);
  await Directory(currentDir).create(recursive: true);

  return StartupConfig(homeDir: homeDir, currentDir: currentDir);
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerNativeLicenses();       //pdfium and the libraries in it, on the license page
  await RustLib.init();          //loads the Rust library (fn_renderer: meshes for the mesh renderer)
  print('main: Rust library ${rendererVersion()}');
  final config = await loadStartupConfig();
  runApp(
    ProviderScope(
      overrides: [
        platformProvider.overrideWith(() => PlatformSettingsNotifier(config.homeDir, config.currentDir)),
      ],
      child: const MyApp(),
    ),
  );
}

/// Root widget. Theme and language come from [settingsProvider] and change live.
/// Navigation: plain [Navigator] everywhere (P4-05); the start screen is the [AppShell] (tabs).
class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    ref.read(editorSetupProvider);
    return MaterialApp(
      scaffoldMessengerKey: scaffoldMessengerKey,
      home: const AppShell(),
      locale: settings.language,
      theme: settings.theme,
      supportedLocales: const [
        Locale('en'),
        Locale('de'),
      ],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}

// To regenerate the language files: flutter gen-l10n
