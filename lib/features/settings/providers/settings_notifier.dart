import 'dart:convert';
import 'dart:io';
import 'package:frognotes/features/settings/models/settings.dart';
import 'package:frognotes/features/settings/models/theme_presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/global_providers.dart';
import '../../editor/providers/document_notifier.dart' show lazyLoadRangeProvider;
import '../../editor/rendering/mesh_page_renderer.dart' show meshCoarseOverviewProvider, meshRendererEnabledProvider;
import 'package:path/path.dart' as p;




class SettingsNotifier extends Notifier<Settings> {


  int currentEditorID = 0;


  late final dir = ref.read(platformProvider).homeDirectory;
  late File file = File(p.join(dir, 'config', 'config.json'));

  bool _loaded = false;

  @override
  Settings build() {
    _init();
    return Settings();
  }

  Future<void> _init() async {
    if (_loaded) return;
    _loaded = true;

    await loadSettings();
  }


  Future<void> setLanguage(String newLanguage) async {

    state = state.copyWith(language: Locale(newLanguage),);

    final config = await loadConfig();
    config['language'] = newLanguage;

    await file.writeAsString(
      jsonEncode(config),
      flush: true,
    );

  }


  /// The preset whose colors exactly match the current colors, or null
  /// if the colors were customized.
  ThemePreset? get activePreset {
    for (final preset in themePresets) {
      if (preset.matches(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: state.onError)) {
        return preset;
      }
    }
    return null;
  }

  /// Applies a preset; its brightness also sets the dark-mode switch.
  Future<void> applyPreset(ThemePreset preset) async {
    await writeColorsToConfig(preset.isDark, preset.toColorScheme());
  }

  Future<void> setDarkMode(bool value) async {
    // A preset with a light/dark counterpart switches to that theme.
    final counterpart = activePreset?.counterpart;
    if (counterpart != null && counterpart.isDark == value) {
      await applyPreset(counterpart);
      return;
    }

    Brightness brightness = Brightness.light;
    if(value){
     brightness = Brightness.dark;
    }

    final colorScheme = ColorScheme(brightness: brightness, primary:darkModeSwitch(state.primary, value), onPrimary: darkModeSwitch(state.onPrimary, value), secondary: darkModeSwitch(state.secondary, value), onSecondary: darkModeSwitch(state.onSecondary, value), error: darkModeSwitch(state.error, value), onError: Colors.white, surface: darkModeSwitch(state.surface, value), onSurface: darkModeSwitch(state.onSurface, value));

    final config = await loadConfig();
    config['darkMode'] = value;
    config['primary'] = colorScheme.primary.toARGB32();
    config['onPrimary'] = colorScheme.onPrimary.toARGB32();
    config['surface'] = colorScheme.surface.toARGB32();
    config['onSurface'] = colorScheme.onSurface.toARGB32();
    config['secondary'] = colorScheme.secondary.toARGB32();
    config['onSecondary'] = colorScheme.onSecondary.toARGB32();

    await file.writeAsString(jsonEncode(config), flush: true,);
    setStateFromConfig(config);         //MaterialApp watches the theme, so it changes without a restart

  }

  Future<void> setAccentColor(Color color) async {

    Brightness brightness = Brightness.light;
    if(state.darkMode){
      brightness = Brightness.dark;
    }

    final seedScheme = ColorScheme.fromSeed(seedColor: color, brightness: brightness);
    final colorScheme = seedScheme.copyWith(primary: color);

    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setPrimaryColor(Color color) async {
    final colorScheme = ColorScheme(primary: color, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setOnPrimaryColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: color, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setSecondaryColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: color, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setOnSecondaryColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: color, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setSurfaceColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: color, onSurface: state.onSurface, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setOnSurfaceColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: color, error: state.error, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setErrorColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: color, onError: state.onError, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }

  Future<void> setOnErrorColor(Color color) async {
    final colorScheme = ColorScheme(primary: state.primary, onPrimary: state.onPrimary, secondary: state.secondary, onSecondary: state.onSecondary, surface: state.surface, onSurface: state.onSurface, error: state.error, onError: color, brightness:  state.theme.brightness);
    await writeColorsToConfig(state.darkMode, colorScheme);
  }



  Future<void> setRenderer(RendererChoice value) async {
    state = state.copyWith(renderer: value);
    ref.read(meshRendererEnabledProvider.notifier).set(value == RendererChoice.mesh);
    final config = await loadConfig();
    config['renderer'] = value.name;
    config.remove('meshRenderer');      //developer switch before R11-02, ignored now
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setShowPageNumbers(bool value) async {
    state = state.copyWith(showPageNumbers: value);
    final config = await loadConfig();
    config['showPageNumbers'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setPageNumberColor(Color color) async {
    state = state.copyWith(pageNumberColor: color);
    final config = await loadConfig();
    config['pageNumberColor'] = color.toARGB32();
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setSelectionHighlight(bool value) async {
    state = state.copyWith(selectionHighlight: value);
    final config = await loadConfig();
    config['selectionHighlight'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setPdfImportAsImages(bool value) async {
    state = state.copyWith(pdfImportAsImages: value);
    final config = await loadConfig();
    config['pdfImportAsImages'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setPdfPixelsPerPoint(int value) async {
    state = state.copyWith(pdfPixelsPerPoint: value);
    final config = await loadConfig();
    config['pdfPixelsPerPoint'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setCoarseOverview(bool value) async {
    state = state.copyWith(coarseOverview: value);
    ref.read(meshCoarseOverviewProvider.notifier).set(value);
    final config = await loadConfig();
    config['coarseOverview'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setLoadedDocumentTabs(int value) async {
    state = state.copyWith(loadedDocumentTabs: value);
    final config = await loadConfig();
    config['loadedDocumentTabs'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setLoadedPages(int value) async {
    state = state.copyWith(loadedPages: value);
    ref.read(lazyLoadRangeProvider.notifier).set((value - 1) ~/ 2);
    final config = await loadConfig();
    config['loadedPages'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setFileManagerGrid(bool value) async {
    state = state.copyWith(fileManagerGrid: value);
    final config = await loadConfig();
    config['fileManagerGrid'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }

  Future<void> setThumbnailPage(ThumbnailPage value) async {
    state = state.copyWith(thumbnailPage: value);
    final config = await loadConfig();
    config['thumbnailPage'] = value.name;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }


  Future<void> setDebugMode(bool value) async {
    state = state.copyWith(debugMode: value);
    final config = await loadConfig();
    config['debugMode'] = value;
    await file.writeAsString(jsonEncode(config), flush: true,);
  }










  Future<void> checkIfConfigFileExists() async {
    if (!await file.exists()) {
      print('couldn\'t find editor_setup.json');
      await generateConfig();
    }
  }


  Future<void> generateConfig() async {       //overwrites config file with default settings

    print("generate");


      final jsonData = {
        'language': 'en',
        'showPageNumbers': true,
        'darkMode': false,
        'primary': Colors.blue.toARGB32(),
        'primaryContainer': Colors.lightBlueAccent.shade100.toARGB32(),
        'onPrimaryContainer': Colors.black87.toARGB32(),
        "secondary":  Colors.blueAccent.toARGB32(),
        'onSurface': Color(0xff333333).toARGB32(),
        'surface': Colors.white.toARGB32(),
        'onPrimary': Colors.black87.toARGB32(),
        'onSecondary': Colors.white.toARGB32(),
        'error': Colors.red.toARGB32(),
        'onError': Colors.white.toARGB32(),
        'debugMode': false,
      };

      try {
        final dir = file.parent;

        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }

        await file.writeAsString(
          jsonEncode(jsonData),
          flush: true,
        );

      } catch (e) {
        print("Error creating json: $e");
      }
    }


  Future<Map<String, dynamic>> loadConfig() async {
    await checkIfConfigFileExists();
    final String jsonString = await file.readAsString();
    return json.decode(jsonString);
  }

  Future<void> loadSettings() async {
    Map<String, dynamic> config = await loadConfig();

    try {
      setStateFromConfig(config);
    } catch (e, stackTrace) {
      print('Error loading config!: $e');
      print(stackTrace);
      print('Reseting Config...');

      await generateConfig();
      setStateFromConfig(config);




    }

  }


  void setStateFromConfig(Map<String, dynamic> config) {
    Brightness brightness = Brightness.light;
    if (config['darkMode'] == true) {
      brightness = Brightness.dark;
    }

    state = state.copyWith(
      language: Locale(config['language']),
      darkMode: config['darkMode'],
      primary: Color(config['primary']),
      primaryContainer: Color(config['primaryContainer']),
      onPrimaryContainer: Color(config['onPrimaryContainer']),
      secondary: Color(config['secondary']),
      onSurface: Color(config['onSurface']),
      surface: Color(config['surface']),
      onPrimary: Color(config['onPrimary']),
      onSecondary: Color(config['onSecondary']),
      error: Color(config['error']),
      onError: Color(config['onError']),
      debugMode: config['debugMode'],
      renderer: RendererChoice.fromConfig(config['renderer']),
      selectionHighlight: config['selectionHighlight'] != false,
      showPageNumbers: config['showPageNumbers'] != false,
      pageNumberColor: config['pageNumberColor'] is int ? Color(config['pageNumberColor']) : null,
      coarseOverview: config['coarseOverview'] == true,
      pdfImportAsImages: config['pdfImportAsImages'] == true,
      pdfPixelsPerPoint: Settings.pdfResolutions.contains(config['pdfPixelsPerPoint'])
          ? config['pdfPixelsPerPoint'] as int
          : Settings.defaultPdfPixelsPerPoint,
      loadedDocumentTabs: Settings.loadedDocumentTabsChoices.contains(config['loadedDocumentTabs'])
          ? config['loadedDocumentTabs'] as int
          : Settings.defaultLoadedDocumentTabs,
      loadedPages: Settings.loadedPagesChoices.contains(config['loadedPages'])
          ? config['loadedPages'] as int
          : Settings.defaultLoadedPages,
      fileManagerGrid: config['fileManagerGrid'] != false,
      thumbnailPage: ThumbnailPage.fromConfig(config['thumbnailPage']),
      theme: ThemeData(colorScheme: ColorScheme(
        brightness: brightness,
        primary: Color(config['primary']),
        onPrimary: Color(config['onPrimary']),
        secondary: Color(config['secondary']),
        onSecondary: Color(config['onSecondary']),
        surface: Color(config['surface']),
        onSurface: Color(config['onSurface']),
        error: Color(config['error']),
        onError: Color(config['onError']),


      ),

      ),
    );
    ref.read(meshRendererEnabledProvider.notifier).set(state.renderer == RendererChoice.mesh);
    ref.read(meshCoarseOverviewProvider.notifier).set(state.coarseOverview);
    ref.read(lazyLoadRangeProvider.notifier).set((state.loadedPages - 1) ~/ 2);
  }

  Future<void> writeColorsToConfig(bool darkMode, ColorScheme colorScheme)async {
    final config = await loadConfig();
    config['darkMode'] = darkMode;
    config['primary'] = colorScheme.primary.toARGB32();
    config['onPrimary'] = colorScheme.onPrimary.toARGB32();
    config['surface'] = colorScheme.surface.toARGB32();
    config['onSurface'] = colorScheme.onSurface.toARGB32();
    config['secondary'] = colorScheme.secondary.toARGB32();
    config['onSecondary'] = colorScheme.onSecondary.toARGB32();
    config['error'] = colorScheme.error.toARGB32();
    config['onError'] = colorScheme.onError.toARGB32();

    await file.writeAsString(jsonEncode(config), flush: true,);
    setStateFromConfig(config);         //MaterialApp watches the theme, so it changes without a restart

  }





  Color darkModeSwitch(Color color, bool darkMode) {
    final hsl = HSLColor.fromColor(color);
    double newLightness;
    if (darkMode) {newLightness = 1.0 - hsl.lightness;}
    else {newLightness = 1.0 - hsl.lightness;}
    newLightness = newLightness.clamp(0.0, 1.0);
    return hsl.withLightness(newLightness).toColor();
  }
}