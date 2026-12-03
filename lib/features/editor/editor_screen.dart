import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

import 'package:frognotes/custom_widgets/custom_interactive_viewer.dart';
import 'package:frognotes/features/editor/components/top_bar/editor_top_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/features/editor/models/tools/tool.dart';
import 'components/document_widget.dart';




import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/models/page/document_view.dart';
import 'package:frognotes/features/editor/rendering/mesh_page_renderer.dart';
import 'package:frognotes/features/editor/rendering/pdf_pages.dart' show EditorViewport;
import 'package:frognotes/core/utils/perf_log.dart';




final editorIndex = 0;

class Editor extends ConsumerStatefulWidget {


  const Editor({super.key, required this.docID});

  /// The document this editor shows (one editor per document tab).
  final int docID;


  @override
  ConsumerState<Editor> createState() => _EditorState();
}



/// Smallest zoom in debug mode (1 = 1 logical px per mm): pages become tiny, for testing the
/// renderer's overview levels.
const double editorDevMinScale = 0.2;

/// Smallest zoom for a page [pageWidth] × [pageHeight] mm on a [screen]: without [debugMode], the
/// page at least 40 % of fit width, or half of fit height if that is smaller (landscape: about
/// two pages above each other).
double editorZoomOutLimit(Size screen, double pageWidth, double pageHeight, {required bool debugMode}) {
  if (debugMode) return editorDevMinScale;
  final fitWidth = screen.width / pageWidth;
  final fitHeight = screen.height / pageHeight;
  return max(editorDevMinScale, min(0.4 * fitWidth, 0.5 * fitHeight));
}

class _EditorState extends ConsumerState<Editor> with WidgetsBindingObserver {

  String pathToFile = 'noFileName';
  Orientation? _lastOrientation;


  final CustomTransformationController _customTransformationController = CustomTransformationController();
  final ScrollController _scrollController = ScrollController();
  double zoomedInSideSpace = 5.0;



  final ValueNotifier<int> currentPage = ValueNotifier<int>(0);
  int newCurrentPage = 0;
  int _activePointers = 0;
  bool _isZooming = false;
  Timer? _zoomStabilityTimer;

  int get docID => widget.docID;

  /// Width of the current page, for zooming. [DocumentModel.currentPageIndex] is a position in
  /// the page list, not in the loaded window, so the page is looked up by ID.
  double get currentPageWidth {
    final doc = ref.read(documentProvider(docID));
    return (doc.currentPage ?? doc.pages.where((p) => !p.isTemp).firstOrNull)?.pageWidth ?? 210;
  }









  @override
  void initState() {
    super.initState();



    pathToFile = ref.read(documentProvider(docID)).pathToFile;
    print("editor: pathToFile: $pathToFile");
    // The document opens where it was left (view stored in the file), else at fit width.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(_restoreView);
      _customTransformationController.addListener(_rememberView);
    });


    WidgetsBinding.instance.addObserver(this);
    PerfLog.start();
    _customTransformationController.addListener(_onTransformationChanged);
    _customTransformationController.addListener(_updateDetailLevel);

  }

  double middle = 0;

  /// Smallest zoom; set in [build] from [editorZoomOutLimit].
  double minScale = editorDevMinScale;
  double maxScale = 16.0;


  bool _lastTapWasFinger = false;

  @override
  Widget build(BuildContext context) {                        //actucally visible elements
    PerfLog.count('editor build');


    final setup =ref.read(editorSetupProvider.select((setup) => setup[editorIndex]));
    Tool selectedTool = ref.watch(editorSetupProvider)[editorIndex].tools[setup.toolIndex];
    bool finger = !selectedTool.finger;

    final currentPage = ref.watch(documentProvider(docID).select((d) => d.currentPageIndex));


    return Scaffold(
      //backgroundColor: Colors.grey[300],                                //background behind pages
      backgroundColor: HSLColor.fromColor(Theme.of(context).colorScheme.surface).withLightness((HSLColor.fromColor(Theme.of(context).colorScheme.surface).lightness * 0.8).clamp(0.0, 1.0)).toColor(),
      appBar: EditorTopBar(docID: docID,
          //onAddPage: _addPage, onRemovePage: _removePage, onSave: saveAsBnf, onUndo: undo, onRedo: redo, currentPage: currentPage, page: _documentWidgetKey.currentState?.getPage(currentPage.value)
      ),           //topbar menu
      body: LayoutBuilder(                                              //pages
          builder: (context, constraints) {

            middle = constraints.maxHeight / 2;
            final page = ref.read(documentProvider(docID)).currentPage;
            minScale = editorZoomOutLimit(constraints.biggest, page?.pageWidth ?? currentPageWidth, page?.pageHeight ?? 297,
                debugMode: ref.watch(settingsProvider.select((s) => s.debugMode)));
            return Stack(children: [
              Listener(                                                    //detecting stylus input for drawing
                onPointerDown: (event) {
                  _activePointers++;
                  _lastTapWasFinger = event.kind == PointerDeviceKind.touch;        //detecting finger input for scrolling/moving/zooming
                },
                onPointerUp: (event) => _activePointers = max(0, _activePointers - 1),
                onPointerCancel: (event) => _activePointers = max(0, _activePointers - 1),
                child: GestureDetector(
                  onDoubleTapDown: (TapDownDetails details) {if (_lastTapWasFinger) {doubleTap(details.localPosition);}},
                  child: CustomInteractiveViewer(
                    customTransformationController: _customTransformationController,
                    panEnabled: finger,
                    scaleEnabled: true,
                    constrained: false,
                    boundaryMargin: const EdgeInsets.all(double.infinity),
                    minScale: minScale,
                    maxScale: maxScale,
                    child: SizedBox(
                        width: constraints.maxWidth,
                        child: EditorViewport(transform: _customTransformationController, child: DocumentWidget(docID: docID)),
                    ),
                  ),
                ),
              ),
              if (ref.watch(settingsProvider.select((s) => s.debugMode)))
                Positioned(right: 16, bottom: 16, child: Text("currentPageIndex: $currentPage", style: TextStyle(fontSize: 24, color: Colors.blueGrey),),),


            ],

            );

          },
        ),






    );
  }








  late final _documentNotifier = ref.read(documentProvider(docID).notifier);

  /// Shows the view stored in the document, or the current page at fit width.
  void _restoreView() {
    final view = _documentNotifier.view;
    final screenWidth = MediaQuery.of(context).size.width;
    if (view == null) {
      final zoom = (screenWidth - 2 * zoomedInSideSpace) / currentPageWidth;
      final doc = ref.read(documentProvider(docID));
      _customTransformationController.value = Matrix4.identity()
        ..translateByDouble(0, -zoom * doc.pageTop(doc.currentPageIndex), 0, 1)
        ..scaleByDouble(zoom, zoom, zoom, 1);
      return;
    }
    final zoom = view.zoom.clamp(minScale, maxScale);
    // Inverse of _rememberView; the horizontal limits are applied by _onTransformationChanged.
    _customTransformationController.value = Matrix4.identity()
      ..translateByDouble(screenWidth / 2 - zoom * (view.x + screenWidth / 2), middle - zoom * view.y, 0, 1)
      ..scaleByDouble(zoom, zoom, zoom, 1);
  }

  /// Keeps the document's view current (saved with the document): zoom and the document point at
  /// the centre of the editor, see [DocumentView].
  void _rememberView() {
    if (!mounted) return;
    final matrix = _customTransformationController.value;
    final zoom = matrix.getMaxScaleOnAxis();
    final screenWidth = MediaQuery.of(context).size.width;
    _documentNotifier.view = DocumentView(
      zoom: zoom,
      x: (screenWidth / 2 - matrix.getTranslation().x) / zoom - screenWidth / 2,
      y: (middle - matrix.getTranslation().y) / zoom,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _customTransformationController
        .removeListener(_onTransformationChanged);
    _customTransformationController.removeListener(_updateDetailLevel);
    _customTransformationController.removeListener(_rememberView);
    _customTransformationController.dispose();

    _scrollController.dispose();

    currentPage.dispose();

    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    final currentOrientation = MediaQuery.of(context).orientation;
    if (currentOrientation != _lastOrientation) {
      _lastOrientation = currentOrientation;
      _onOrientationChanged(currentOrientation);
    }
  }

  void doubleTap(Offset position) {
    final double pageWidth = currentPageWidth;
    final transformation = _customTransformationController.value;
    final currentZoom = transformation.getMaxScaleOnAxis();
    double translateY = transformation.getTranslation().y;
    double translateX = transformation.getTranslation().x;
    double targetZoom = (MediaQuery.of(context).size.width - 2 * zoomedInSideSpace) / pageWidth;


    bool zoomingIn = currentZoom != targetZoom;
    double newZoom = zoomingIn ? targetZoom : 1.6;


    final tapY = position.dy;
    final tapX = position.dx;
    final newTranslateY = newZoom/currentZoom*(translateY-tapY)+tapY;           //this formula makes it that the position youve double clicked is still in the same place on the screen after the zooming
    final newTranslateX = newZoom/currentZoom*(translateX-tapX)+tapX;           //not sure how effective this is for x, since the x value is limited by the page boundries

    final newMatrix = Matrix4.identity()
      ..translate(newTranslateX, newTranslateY)
      ..scale(newZoom)
    ;
    _customTransformationController.value = newMatrix;
  }

  void _onOrientationChanged(Orientation newOrientation) {                      //when user rotates device
    WidgetsBinding.instance.addPostFrameCallback((_) {                          //has to be done 1 frame later
      final double pageWidth = currentPageWidth;

      final screenSize = MediaQuery.of(context).size;
      final screenWidth = screenSize.width;

      double zoom = _customTransformationController.value.getMaxScaleOnAxis();

      double translateX = _customTransformationController.value.getTranslation().x;
      double translateY = _customTransformationController.value.getTranslation().y;

      double centerX = -screenWidth * (zoom - 1) / 2;
      double centerOffsetX = (pageWidth * zoom - screenWidth) / 2;


      if (pageWidth * zoom < (screenWidth) - 2 * zoomedInSideSpace) {
        translateX = centerX;
      } else if (translateX > centerX + centerOffsetX + zoomedInSideSpace) {
        translateX = centerX + centerOffsetX + zoomedInSideSpace;
      } else if (translateX < centerX - centerOffsetX - zoomedInSideSpace) {
        translateX = centerX - centerOffsetX - zoomedInSideSpace;
      }

      if (translateY > 0) {
        translateY = 0;
      }

      final matrix = Matrix4.identity()
        ..translate(translateX, translateY)
        ..scale(zoom);

      _customTransformationController.value = matrix;
    });
  }

  bool _isUpdatingTransform = false;






  int counter = 0;

  double oldZoom = 0;

  /// Mesh renderer of this document (null with the Dart renderer).
  late final MeshPageRenderer? _meshRenderer = switch (ref.read(documentProvider(docID).notifier).renderer) {
    MeshPageRenderer r => r,
    _ => null,
  };

  /// Tells the mesh renderer the detail level for the current zoom (R8-03). Only a level change
  /// does work (the open pages are fetched at the new level); no widget rebuilds.
  void _updateDetailLevel() {
    final renderer = _meshRenderer;
    if (renderer == null || !mounted) return;
    final scale = _customTransformationController.value.getMaxScaleOnAxis();
    renderer.setLevel(docID, renderer.levelForScale(docID, scale, MediaQuery.devicePixelRatioOf(context)));
  }

  Future<void> _onTransformationChanged() async {
    PerfLog.count('transform');

    final doc = ref.read(documentProvider(docID));
    int currentPage = doc.currentPageIndex;
    if (currentPage>doc.pageHeights.length-1) {
      currentPage = doc.pageHeights.length-1;
    }


    final double pageWidth = currentPageWidth;



    if (_isUpdatingTransform) return;

    _isUpdatingTransform = true;



    try {
      final screenWidth = MediaQuery.of(context).size.width;
      double zoom = _customTransformationController.value.getMaxScaleOnAxis();
      double translateX = _customTransformationController.value.getTranslation().x;
      double translateY = _customTransformationController.value.getTranslation().y;
      double centerX = -screenWidth * (zoom - 1) / 2; //formula for calculating the centered position depending on device screen and zoom level
      double centerOffsetX = (pageWidth * zoom - screenWidth) / 2; //how much the page is moved to left or right when zoomed in and not entire page is visible


      if (pageWidth * zoom < (screenWidth) - 2 *
          zoomedInSideSpace) { //if the entire width of the page is visible center the page
        translateX = centerX;
      }
      else if ((translateX > centerX + centerOffsetX +
          zoomedInSideSpace)) { //zoomed in enough that only part of width is visible, prevents it from moving the page too far to the right
        translateX = centerX + centerOffsetX + zoomedInSideSpace;
      }
      else if ((translateX < centerX - centerOffsetX -
          zoomedInSideSpace)) { //zoomed in enough that only part of width is visible, prevents it from moving the page too far to the left
        translateX = centerX - centerOffsetX - zoomedInSideSpace;
      }


      if (translateY > 0) {
        translateY = 0;
      }


      final scrollY = -(translateY + middle * (zoom - 1)) / zoom;

      bool zoomChanged = (zoom - oldZoom).abs() > 0.00001;
      
      if (zoomChanged) {
        _isZooming = true;
        _zoomStabilityTimer?.cancel();
        _zoomStabilityTimer = Timer(const Duration(milliseconds: 200), () {
          if (mounted) {
            PerfLog.log('zoom settled (editor setState)');
            setState(() {
              _isZooming = false;
            });
          }
        });
      }

      if (!_isZooming && _activePointers <= 1) {
        double scroll = 0;

        for (int i = 0; i < doc.pageHeights.length; i++) {
          if (scroll <= scrollY + middle && scrollY + middle <= scroll + doc.pageHeights[i] + 24) {
            newCurrentPage = i;
            break;
          }
          scroll = scroll + doc.pageHeights[i] + 24;
        }

        if (currentPage != newCurrentPage) {
          currentPage = newCurrentPage;
          print("editor: scrollY = $scrollY, zoom=$zoom translateY = $translateY");
          print("editor: setcurrentpage $newCurrentPage");
          PerfLog.log('current page -> $newCurrentPage (zoom ${zoom.toStringAsFixed(2)})');
          unawaited(ref.read(documentProvider(docID).notifier).setCurrentPageIndex(newCurrentPage));
        }
      }

      oldZoom = zoom;

      counter++;
      if (counter > 10) {
        counter = 0;
      }

      final matrix = Matrix4.identity()
        ..translate(translateX, translateY)
        ..scale(zoom);


      if (!_matrixEquals(_customTransformationController.value, matrix)) {
        _customTransformationController.value = matrix;
      }
    }
    finally {
      _isUpdatingTransform = false;
    }
  }


  bool _matrixEquals(Matrix4 a, Matrix4 b) {
    for (int i = 0; i < 16; i++) {
      if (a.storage[i] != b.storage[i]) return false;
    }
    return true;
  }

}