import 'package:flutter/material.dart';

/// Page renderer choice (D21): the mesh renderer is the default, the classic Dart renderer stays
/// as a fallback selectable by hand. Stored as its [name] under the config key `renderer`.
enum RendererChoice {
  mesh,
  classic;

  /// Unknown or missing values (configs from before R11-02) fall back to [mesh].
  static RendererChoice fromConfig(Object? value) =>
      values.firstWhere((r) => r.name == value, orElse: () => mesh);
}

/// Which page of a note the file manager shows as its thumbnail. Stored as its [name] under the
/// config key `thumbnailPage`.
enum ThumbnailPage {
  first,
  last;

  static ThumbnailPage fromConfig(Object? value) =>
      values.firstWhere((t) => t.name == value, orElse: () => first);
}


class Settings {



  //general
  final Locale language;  //language of app
  final bool showPageNumbers; //displaying a number in he bottom right of pages, when enabled
  final Color pageNumberColor;

  //Design
  final bool darkMode; //   0==auto; 1==bright; 2==dark

  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color secondary;
  final Color onSecondary;
  final Color surface;
  final Color onSurface;
  final Color error;
  final Color onError;
  final ThemeData theme;
  final bool restartRequest;


  //editor
  /// Renderer for documents opened afterwards (R11-02): mesh by default, classic as fallback.
  final RendererChoice renderer;
  /// Selected strokes are drawn over a wider copy in the selection colour (R10-03).
  final bool selectionHighlight;

  //danger zone
  final bool debugMode; //when enabled shows additional information like grid of page-tiles and pageID
  /// Coarser overview levels in the mesh renderer (R8-03, developer setting).
  final bool coarseOverview;

  /// Developer setting: import PDFs the way it was before M6, each page rendered once into a
  /// background image (at [pdfPixelsPerPoint]) instead of storing the PDF (project owner
  /// 2026-12-02, for comparison).
  final bool pdfImportAsImages;
  /// Resolution of pages imported as images, in pixels per PDF point (1/72 inch); 6 = 432 dpi
  /// (default, project owner 2026-11-29). [pdfResolutions] are the choices.
  final int pdfPixelsPerPoint;
  static const pdfResolutions = [2, 3, 4, 6];
  static const defaultPdfPixelsPerPoint = 6;

  /// How many document tabs keep their document loaded (TB-03); the tab used longest ago is saved
  /// and unloaded beyond that. Default 5 (project owner 2026-11-30, after measuring on the tablet).
  final int loadedDocumentTabs;
  static const loadedDocumentTabsChoices = [1, 2, 3, 4, 5, 6, 8, 10];
  static const defaultLoadedDocumentTabs = 5;

  /// Pages kept loaded in an open document: the current page and as many on each side
  /// (developer setting; default 3, i.e. one on each side). Odd, so the window is symmetric.
  final int loadedPages;
  static const loadedPagesChoices = [3, 5, 7, 9];
  static const defaultLoadedPages = 3;

  /// The file manager shows files as a grid of thumbnails (else as a list).
  final bool fileManagerGrid;
  /// The page of a note shown as its thumbnail.
  final ThumbnailPage thumbnailPage;





  Settings({
    bool? darkMode,
    Color? primary,
    Color? secondary,
    Color? onSurface,
    Color? surface,
    Color? onPrimary,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? onSecondary,
    Color? error,
    Color? onError,
    Locale? language,
    bool? showPageNumbers,
    Color? pageNumberColor,
    bool? debugMode,
    RendererChoice? renderer,
    bool? selectionHighlight,
    bool? coarseOverview,
    bool? pdfImportAsImages,
    int? pdfPixelsPerPoint,
    int? loadedDocumentTabs,
    int? loadedPages,
    bool? fileManagerGrid,
    ThumbnailPage? thumbnailPage,
    ThemeData? theme,
    bool? restartRequest,
  }) : darkMode = darkMode ?? false,
        primary = primary ?? Colors.brown,
        primaryContainer = primaryContainer ?? Colors.grey,
        onPrimaryContainer = onPrimaryContainer ?? Colors.grey,
        secondary = secondary ?? Colors.grey,
        onSurface = onSurface ?? Colors.white,
        surface = surface ?? Colors.white,
        onPrimary = onPrimary ?? Colors.black,
        onSecondary = onSecondary ?? Colors.deepPurpleAccent,
        error = error ?? Colors.red,
        onError = onError ?? Colors.white,
        language = language ?? const Locale('en'),
        showPageNumbers = showPageNumbers ?? true,
        pageNumberColor = pageNumberColor ?? const Color(0xFF616161),
        debugMode = debugMode ?? false,
        renderer = renderer ?? RendererChoice.mesh,
        selectionHighlight = selectionHighlight ?? true,
        coarseOverview = coarseOverview ?? false,
        pdfImportAsImages = pdfImportAsImages ?? false,
        pdfPixelsPerPoint = pdfPixelsPerPoint ?? defaultPdfPixelsPerPoint,
        loadedDocumentTabs = loadedDocumentTabs ?? defaultLoadedDocumentTabs,
        loadedPages = loadedPages ?? defaultLoadedPages,
        fileManagerGrid = fileManagerGrid ?? true,
        thumbnailPage = thumbnailPage ?? ThumbnailPage.first,
        theme = theme ?? ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue ,brightness: Brightness.light,)),
        restartRequest = restartRequest ?? false
  ;



  Settings copyWith({
    bool? darkMode,
    Color? primary,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? secondary,
    Color? onSurface,
    Color? surface,
    Color? onPrimary,
    Color? onSecondary,
    Color? error,
    Color? onError,
    Locale? language,
    bool? showPageNumbers,
    Color? pageNumberColor,
    bool? debugMode,
    RendererChoice? renderer,
    bool? selectionHighlight,
    bool? coarseOverview,
    bool? pdfImportAsImages,
    int? pdfPixelsPerPoint,
    int? loadedDocumentTabs,
    int? loadedPages,
    bool? fileManagerGrid,
    ThumbnailPage? thumbnailPage,
    ThemeData? theme,
    bool? restartRequest,


  }) {
    return Settings(
      darkMode: darkMode?? this.darkMode,
      primary: primary?? this.primary,
      primaryContainer: primaryContainer ?? this.primaryContainer,
      onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
      secondary: secondary?? this.secondary,
      onSurface: onSurface ?? this.onSurface,
      surface: surface ?? this.surface,
      onPrimary: onPrimary ?? this.onPrimary,
      onSecondary: onSecondary ?? this.onSecondary,
      error: error ?? this.error,
      onError: onError ?? this.onError,
      language: language ?? this.language,
      showPageNumbers: showPageNumbers ?? this.showPageNumbers,
      pageNumberColor: pageNumberColor ?? this.pageNumberColor,
      debugMode: debugMode ?? this.debugMode,
      renderer: renderer ?? this.renderer,
      selectionHighlight: selectionHighlight ?? this.selectionHighlight,
      coarseOverview: coarseOverview ?? this.coarseOverview,
      pdfImportAsImages: pdfImportAsImages ?? this.pdfImportAsImages,
      pdfPixelsPerPoint: pdfPixelsPerPoint ?? this.pdfPixelsPerPoint,
      loadedDocumentTabs: loadedDocumentTabs ?? this.loadedDocumentTabs,
      loadedPages: loadedPages ?? this.loadedPages,
      fileManagerGrid: fileManagerGrid ?? this.fileManagerGrid,
      thumbnailPage: thumbnailPage ?? this.thumbnailPage,
      theme: theme ?? this.theme,
      restartRequest: restartRequest ?? this.restartRequest,

    );
  }
}