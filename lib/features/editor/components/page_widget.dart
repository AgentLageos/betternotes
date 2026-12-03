import 'package:frognotes/core/utils/perf_log.dart';
import 'dart:async';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frognotes/features/editor/components/drawer_widget.dart';
import 'package:frognotes/features/editor/components/laser_trail.dart';
import 'package:frognotes/features/editor/editing/partial_erase.dart';
import 'package:frognotes/features/editor/editing/lasso.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/models/tools/shape_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/models/tools/tool.dart';
import 'package:frognotes/features/editor/models/page/image_model.dart';
import 'package:frognotes/features/editor/models/page/text_box_model.dart';
import 'package:frognotes/features/editor/models/tools/text_tool.dart';

import 'package:frognotes/features/editor/models/page/stroke.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:frognotes/core/providers/global_providers.dart';
import 'package:frognotes/features/editor/components/selection_drawer.dart';

import '../models/tools/line_tool.dart';
import '../editing/line_curve.dart';
import '../editing/fountain_pen.dart';
import '../editing/scratch_erase.dart';
import '../editing/shape_recognition.dart';
import '../providers/document_notifier.dart';
import 'package:frognotes/core/utils/id_generator.dart';
import '../rendering/page_tiles.dart';
import '../rendering/pdf_pages.dart' show EditorViewport;
import '../rendering/dart_page_renderer.dart';





class PageWidget extends ConsumerStatefulWidget {
  final int docID;
  final int pageIndex;
  final int pageID;





  const PageWidget({
    super.key,
    required this.docID,
    required this.pageIndex,
    required this.pageID,

  });

  @override
  ConsumerState<ConsumerStatefulWidget> createState() => PageWidgetState();
}

class PageWidgetState extends ConsumerState<PageWidget> {


  bool newStroke = true;

  double pageHeight=297;
  double pageWidth=210;

  Set<int> activePointers = {};

  late final bool usesDartRenderer = ref.read(documentProvider(widget.docID).notifier).renderer is DartPageRenderer;



  double eraseRadius = 10.0;      //size of the eraser
  Offset? _eraserPosition;        //position of eraser

  final GlobalKey _canvasKey = GlobalKey();                                     //detecting if user writes out of bounds

  bool penUsed = false;

  bool eraserUsed = false;                                                      //used for undo, preventing adding command when eraser instead of pen was used

  int pageIndex = 0;

  late final int pageID;

  double variableWidth = 0.5;

  List<Stroke> activeStrokes = [];
  List<Stroke> erasedStrokes = [];

  /// Shape recognition of the pen tool: when the pen rests ([_holdDuration], moving less than
  /// [_holdSlop] mm) at the end of a stroke, the stroke is replaced by its clean shape. After
  /// that ([_shapeSnapped]) the rest of the touch is ignored until the pen is lifted.
  static const _holdDuration = Duration(milliseconds: 500);
  static const _holdSlop = 1.0;
  Timer? _holdTimer;
  Offset? _holdAnchor;
  int? _holdPointer;
  bool _shapeSnapped = false;
  /// Strokes already committed to the document but not yet visible in the rendered page; drawn
  /// like active strokes until [PageRenderer.updateStrokes] completes, so they never disappear.
  List<Stroke> pendingStrokes = [];

  /// The live layer (strokes being drawn, pending strokes, laser). Pen moves call
  /// [LiveStrokes.changed] instead of `setState`, so only that layer repaints (R9-03).
  late final LiveStrokes _live = LiveStrokes(
    // While a selection is active, activeStrokes are the selected strokes, drawn by selection.
    active: () => [...pendingStrokes, if (!selectionActive) ...activeStrokes, for (final piece in _erasePieces) piece.stroke],
    laser: () => _laser.traces(),
    curve: () => _curveOpen ? _curve : null,
    selection: () => selectionActive
        ? LiveSelection(
            strokes: activeStrokes,
            transform: _selectionTransform,
            images: activeImages,
            texts: activeTexts,
            // no highlight while scaling: its copies would be rebuilt on every move too
            highlight: ref.read(settingsProvider).selectionHighlight && selectionOperation != 2 && selectionOperation != 3
                ? _selectionColor
                : null,
          )
        : null,
  );

  /// Move and rotate of the selection since the last pointer-up (R10-03): applied when drawing,
  /// so the selected strokes keep their meshes while dragging; moved into their points at pen-up
  /// ([_applySelectionTransform]). Scaling changes the points directly (exact preview, decided
  /// with the project owner 2026-11-29: a stretched transform would also stretch line widths).
  Matrix4 _selectionTransform = Matrix4.identity();

  /// Colours of the selection being made or edited, from its selection tool (taken when the lasso
  /// starts): area (fill, outline, highlight) and controls (handles, menu).
  Color _selectionColor = Colors.blue;
  Color _selectionControlColor = Colors.red;

  /// Applies [step] to the selection: to its matrix and to the outline (4 points, cheap).
  void _transformSelection(Matrix4 step) {
    _selectionTransform = step.multiplied(_selectionTransform);
    final outline = selectionStrokes.last;
    selectionStrokes[selectionStrokes.length - 1] = outline.copyWith(points: [
      for (final p in outline.points) p.copyWith(pos: MatrixUtils.transformPoint(step, p.pos)),
    ]);
  }

  /// Moves the pending move / rotation into the selected strokes' points.
  void _applySelectionTransform() {
    if (_selectionTransform.isIdentity()) return;
    final m = _selectionTransform;
    activeStrokes = [
      for (final stroke in activeStrokes)
        stroke.copyWith(points: [for (final p in stroke.points) p.copyWith(pos: MatrixUtils.transformPoint(m, p.pos))]),
    ];
    // move and rotation only: the box turns about its corner by the matrix's angle
    final angle = atan2(m.storage[1], m.storage[0]);
    activeTexts = [
      for (final text in activeTexts)
        text.copyWith(position: MatrixUtils.transformPoint(m, text.position), rotation: text.rotation + angle),
    ];
    _selectionTransform = Matrix4.identity();
  }

  /// Partial eraser (R10-02), during one drag: the pieces of the strokes it cut (those are hidden
  /// through [erasedStrokes]), drawn in the live layer, each with the ID of the page stroke it came
  /// from. Committed at pen-up in one undo step, at their stroke's place in the stroke order.
  List<({Stroke stroke, int originID})> _erasePieces = [];

  /// Line tool curve (ET-03): sine/zigzag curves and dashed/dotted lines are drawn as a
  /// [LineCurve] and stay editable with handles after pen-up ([_curveOpen]) until a touch next to
  /// them commits them ([_commitCurve]); switching tools commits too.
  LineCurve? _curve;
  bool _curveOpen = false;
  int? _curveToolID;
  int _curveStrokeID = 0;
  /// Where drawing started (the centre with `LineOrigin.center`).
  Offset _curveInitial = Offset.zero;
  /// The handle being dragged, by which pointer, where the drag started and the curve then.
  CurveHandle? _curveDrag;
  int? _curveDragPointer;
  Offset _curveDragFrom = Offset.zero;
  LineCurve? _curveBeforeDrag;
  /// A touch that only closed the curve: its moves draw nothing.
  int? _swallowedPointer;
  /// Handle hit radius (mm), like the selection's.
  static const double _curveHitRadius = 3;

  /// Captured for committing an open curve when the widget goes away (ref can't be used then).
  late final DocumentNotifier _documentNotifier = ref.read(documentProvider(docID).notifier);

  /// Laser strokes and their fade (R10-04).
  late final LaserTrail _laser = LaserTrail(onChanged: () => _live.changed());

  late double lastPressure;



  Rect rect = Rect.fromLTWH(0, 0, 53, 50);


  List<Stroke> selectionStrokes = [];           //used for displaying and calculation the selection area
  bool selectionActive = false;
  int selectionOperation = -1;
  Offset oldPosition = Offset(0,0);

  List<ImageModel> activeImages = [];

  List<ImageModel> erasedImages = [];

  /// Selected text boxes (hidden on the page, drawn by the live layer while selected).
  List<TextBoxModel> activeTexts = [];

  /// Text boxes the eraser touched during the current drag (hidden, removed at pen-up).
  List<TextBoxModel> erasedTexts = [];

  // ------------------------------------------------------------ text tool

  /// The text box open for typing (as it was when opened; [_textIsNew] if it isn't on the page
  /// yet), shown as a text field instead of on the page.
  TextBoxModel? _editingText;
  /// [_editingText] as it was opened (the field may have been recoloured since).
  TextBoxModel? _textOriginal;
  bool _textIsNew = false;
  /// True from the start of [_commitText] until the document has the result: the field stays (read
  /// only), so neither the old text nor a gap shows meanwhile.
  bool _textCommitting = false;
  final TextEditingController _textController = TextEditingController();
  late final FocusNode _textFocus = FocusNode()..addListener(() {
    if (!_textFocus.hasFocus) _commitText();
  });
  /// A touch with the text tool: its pointer, where it started (global) and whether its down
  /// closed the text box being typed (then its up opens nothing).
  int? _textPointer;
  Offset _textDown = Offset.zero;
  bool _textClosedOnDown = false;
  /// A touch that moves less than this (logical pixels) is a tap.
  static const double _tapSlop = 12;
  /// Screen pixels per mm while the box is open. The field is laid out at screen size and scaled
  /// back by this inside the page: under the page's zoom Flutter would draw the field's selection
  /// handles and menu zoomed too (13× on the tablet at fit width).
  double _textScale = 1;
  Listenable? _viewport;
  /// The app going to the background closes the open text box, so its text is saved.
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onHide: _commitText);

  int get docID => widget.docID;
  final int editorIndex = 0;



//storing initial states of elements that are modified by selection, needed undo/redo with SelectionOperationCommand
  List<Stroke> rememberActiveStrokes = [];
  List<ImageModel> rememberActiveImages = [];



  late final settings = ref.read(settingsProvider);













  @override
  void initState() {

    super.initState();
    pageIndex = widget.pageIndex;
    pageID = widget.pageID;

    WidgetsBinding.instance.addPostFrameCallback((_) {
    });

  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lifecycle;
    final viewport = EditorViewport.of(context);
    if (!identical(viewport, _viewport)) {
      _viewport?.removeListener(_viewChanged);
      _viewport = viewport;
      viewport?.addListener(_viewChanged);
    }
  }

  /// Zoom changed while a text box is open: the field follows the new scale.
  void _viewChanged() {
    if (_editingText == null) return;
    final scale = _screenScale();
    if ((scale - _textScale).abs() > _textScale * 0.001) setState(() => _textScale = scale);
  }

  /// Logical screen pixels per mm of the page.
  double _screenScale() {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return 1;
    final scale = box.getTransformTo(null).getMaxScaleOnAxis();
    return scale > 0 ? scale : 1;
  }

  @override
  void dispose() {
    _viewport?.removeListener(_viewChanged);
    _lifecycle.dispose();
    final curve = _curve;
    if (curve != null && _curveOpen) {
      // Leaving the page with an open curve keeps it (as if tapped next to it).
      final stroke = curve.toStroke(strokeID: _curveStrokeID);
      unawaited(_documentNotifier.modifyElements(pageID, [stroke], [], [], []).catchError((Object e) {
        print('page_widget: committing the open curve failed: $e');
      }));
    }
    final editing = _editingText;
    if (editing != null && !_textCommitting) {
      // Leaving the page while typing keeps the text.
      final (add, remove) = _textResult(_textOriginal ?? editing, editing, _textController.text, _textIsNew);
      if (add != null || remove != null) {
        unawaited(_documentNotifier.modifyElements(pageID, [], [], [], [], addTexts: [?add], removeTexts: [?remove]).catchError((Object e) {
          print('page_widget: committing the text failed: $e');
        }));
      }
    }
    _textFocus.dispose();
    _textController.dispose();
    _holdTimer?.cancel();
    activeStrokes.clear();
    _laser.dispose();
    _live.dispose();

    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    PerfLog.count('page build');
    _documentNotifier; // captured while ref is usable
    // Another tool (or the line tool changed in its menu): an open curve is committed.
    ref.listen(editorSetupProvider.select((s) => s[editorIndex].tools[s[editorIndex].toolIndex]), (_, tool) {
      if (_curve != null && (_curveOpen || tool.toolID != _curveToolID)) _commitCurve();
      if (tool is! TextTool) _commitText();
    });
    // A colour picked while typing recolours the open text box.
    ref.listen(editorSetupProvider.select((s) => s[editorIndex].colors[s[editorIndex].colorIndex]), (_, color) {
      final editing = _editingText;
      if (editing != null && !_textCommitting) setState(() => _editingText = editing.copyWith(color: color));
    });


    final doc = ref.watch(documentProvider(docID));



    final setup =ref.read(editorSetupProvider.select((setup) => setup[editorIndex]));

    Tool selectedTool = ref.read(editorSetupProvider)[editorIndex].tools[setup.toolIndex];
    final selectionColor = _selectionControlColor;      //the selection menu's buttons
    // The colour the colour button applies (colorSelection), shown on the button; watched alone, so
    // only a colour change rebuilds.
    final penColor = ref.watch(editorSetupProvider.select((s) => s[editorIndex].colors[s[editorIndex].colorIndex]));


    final page = doc.pages.where((p) => p.pageID == pageID).firstOrNull;
    if (page == null) {
      return const SizedBox();
    }
    pageIndex = doc.pageList.indexWhere((p) => p == pageID);




    double pageHeight = page.pageHeight;
    double pageWidth = page.pageWidth;


    return
      Center(
        child: Stack(
          children: [


            Container(
              key: _canvasKey,
              height: pageHeight,
              width: pageWidth,
              decoration: BoxDecoration(
                color: page.pageColor,
                boxShadow: [BoxShadow(color: Colors.grey.shade700, blurRadius: 4)],
              ),


            ),
            if (settings.debugMode) Container(
              height: pageHeight,
              width: pageWidth,
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.red,
                  width: 2,
                ),
              ),
            ),


            Listener(
                onPointerDown: (event) {
                  if (_curveOpen && _curve != null && _takesCurveTouch(event, selectedTool)) {
                    _curvePointerDown(event);
                    return;
                  }
                  if(selectionActive){
                    handleSelectionStart(event, selectedTool);
                    return;
                  }
                  // the current tool: the page doesn't rebuild when the tool changes
                  final textTool = ref.read(editorSetupProvider.select((s) => s[editorIndex].tools[s[editorIndex].toolIndex])) is TextTool;
                  if (_editingText != null || textTool) {
                    _textPointerDown(event);
                    if (textTool) return;
                  }

                  activePointers.add(event.pointer);
                  _pointerMove(event, activePointers.length);
                },
                onPointerMove: (event) {_pointerMove(event, activePointers.length);},
                onPointerUp: (event) {
                  if (event.pointer == _textPointer) {
                    _textPointerUp(event);
                    return;
                  }
                  _pointerUp(event);
                },
                behavior: HitTestBehavior.opaque,

                child: Stack(
                    children: [
                      DrawerWidget(pageID: pageID, docID: docID, live: _live, erasedStrokes: erasedStrokes, erasedImages: selectionActive ? erasedImages : const [],
                          hiddenTextIDs: {
                            if (selectionActive) for (final t in activeTexts) t.textID,
                            for (final t in erasedTexts) t.textID,
                            ?_editingText?.textID,
                          }),
                      //VVV  displaying selection outline and selection menu   VVV
                      SelectionDrawer(repaint: _live, controlColor: _selectionControlColor, applyColor: penColor, width: pageWidth, height: pageHeight, selectionStrokes: selectionStrokes, selectionActive: selectionActive, selectionOperation: selectionOperation, selectionColor: selectionColor, deleteSelection: () { deleteSelection(); }, copySelection: () { copySelection();}, colorSelection: () { colorSelection(ref); },),
                      //displaying pagenumber (and pageid in debug mode), NEEDS TO BE HERE SO STYLUS IS RECOGNIZED OVER TEXT AND DOESNT GET OVERLAYED WHILE ERASING
                      if (settings.debugMode || ref.watch(settingsProvider.select((s) => s.showPageNumbers)))
                        Positioned(right: 16, bottom: 16, child: Text(
                          settings.debugMode ? "$pageID    ${pageIndex + 1}" : "${pageIndex + 1}",
                          style: TextStyle(fontSize: 12, color: ref.watch(settingsProvider.select((s) => s.pageNumberColor))),
                        ),),
                      // Loading indicator until the Dart renderer has tiles (the mesh renderer is fast enough without).
                      if(usesDartRenderer && ref.watch(pageTilesProvider.select((m) => m[(docID: docID, pageID: pageID)]?.isEmpty ?? true)))   Positioned.fill(
                        child: IgnorePointer(
                          child: Center(
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: CircularProgressIndicator(
                                strokeWidth: 3,
                              ),
                            ),
                          ),
                        ),
                      ),

                    ]
                )

            ),



            if (selectedTool is EraserTool && _eraserPosition != null)
              Positioned(
                left: _eraserPosition!.dx - selectedTool.width,
                top: _eraserPosition!.dy - selectedTool.width,
                child: IgnorePointer(
                  child: Container(
                    width: selectedTool.width * 2,
                    height: selectedTool.width * 2,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.3),
                      border: Border.all(color: Colors.black54, width: selectedTool.width / 20),
                    ),
                  ),
                ),
              ),
            if (_editingText case final editing?) _textField(editing),
          ],
        ),
      );

  }


  void _pointerMove(PointerEvent event, int activePointers) {
    if (event.pointer == _swallowedPointer) return;
    final curve = _curve;
    final handle = _curveDrag;
    if (curve != null && handle != null && event.pointer == _curveDragPointer) {
      final canvasBox = _canvasKey.currentContext!.findRenderObject() as RenderBox;
      final pos = canvasBox.globalToLocal(event.position);
      final tool = ref.read(editorSetupProvider)[editorIndex].tools.where((t) => t.toolID == _curveToolID).firstOrNull;
      final grid = tool is LineTool && tool.snapToGrid ? tool.gridSize : null;
      _curve = (_curveBeforeDrag ?? curve).drag(handle, pos - _curveDragFrom, grid: grid);
      activeStrokes = [_curve!.toStroke(strokeID: _curveStrokeID)];
      _live.changed();
      return;
    }


    final setup = ref.read(editorSetupProvider.select((setup) => setup[editorIndex]));
    final color = setup.colors[setup.colorIndex];
    final width = setup.widths[setup.widthIndex];
    final selectedTool = setup.tools[setup.toolIndex];

    final page = ref.read(documentProvider(docID)).pages.firstWhere((p) => p.pageID == pageID);

    //prevents writing next to page


    if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus || selectedTool.finger && activePointers == 1) {
      final RenderBox canvasBox = _canvasKey.currentContext!.findRenderObject() as RenderBox;
      final Offset localPosition = canvasBox.globalToLocal(event.position);
      if (selectedTool is PenTool) {                                                             //if pen (selectedTool==0)is selected
        if (_shapeSnapped) return;      // the stroke became a shape: the rest of this touch draws nothing

        if(selectedTool.penType == PenType.normal || selectedTool.penType == PenType.fountain && selectedTool.finger) {
          addPointsToActiveStrokes(color, PointModel(pos: localPosition, width: width));
        }
        else if (selectedTool.penType == PenType.marker) {
          // Wider than pens with the same width bar; drawn see-through under the ink (ET-02).
          addPointsToActiveStrokes(color, PointModel(pos: localPosition, width: width * Stroke.markerWidthFactor), ink: StrokeInk.marker);
        }
        else if (selectedTool.penType == PenType.pencil) {
          // Pressure changes the width (like the fountain pen); drawn see-through with grain (ET-04).
          addPointsToActiveStrokes(color, PointModel(pos: localPosition, width: event.kind == PointerDeviceKind.touch ? width : _pressureWidth(width, event.pressure)), ink: StrokeInk.pencil);
        }
        else if (selectedTool.penType == PenType.fountain) {
          // pressure curve, smoothed over the distance moved (see FountainPen)
          final previous = _lastFixedPoint;
          final pressure = normalizedPressure(event.pressure, event.pressureMin, event.pressureMax);
          addPointsToActiveStrokes(color, PointModel(pos: localPosition, width: FountainPen.nextWidth(width, pressure, previous, localPosition)));

        }
        if (selectedTool.shapeRecognition) _watchHold(event.pointer, localPosition);
        _live.changed();

      }
      else if (selectedTool is EraserTool) {                                                      //if erase (selectedTool==1) is selected
        _erasing = true;

        eraseRadius = selectedTool.width;
        final previous = _eraserPosition;
        _eraserPosition = localPosition; //update eraser circle  position
        // The path since the last event in steps of at most half the radius, so a fast move
        // can't skip strokes (R10-02).
        final steps = eraserSteps(previous, localPosition, eraseRadius);

        // A set, not erasedStrokes.contains: that scan made every event cost (page strokes ×
        // erased strokes) and froze long erase drags (FX-01).
        final alreadyErased = {for (final s in erasedStrokes) s.strokeID};
        if (selectedTool.partial) {
          _partialErase(page.strokes, steps, alreadyErased);
        } else {
          erasedStrokes.insertAll(0, page.strokes.where((stroke) => !alreadyErased.contains(stroke.strokeID) &&
              steps.any((center) => strokeHitByEraser(stroke, center, eraseRadius))).toList());
        }


        for (final img in page.images) {
          final corners = getRotatedRectCorners(img.position, img.width, img.height, img.rotation);

          if (!circleIntersectsPolygonEdge(localPosition, eraseRadius, corners)) continue;

          erasedImages.add(img);

          ref.read(documentProvider(docID).notifier).modifyElementsExecute(pageID,[], [], [], [img.imageID]);
        }

        final erasedTextIDs = {for (final t in erasedTexts) t.textID};
        for (final text in page.texts) {
          if (erasedTextIDs.contains(text.textID)) continue;
          final corners = text.corners;
          if (steps.any((center) => text.contains(center) || circleIntersectsPolygonEdge(center, eraseRadius, corners))) {
            erasedTexts.add(text);
          }
        }

        setState(() {});

      }

      else if (selectedTool is ShapeTool) {                                                      //if erase (selectedTool==1) is selected
        addShapePointsToActiveStroke(selectedTool, color, PointModel(pos: localPosition, width: width));
        _live.changed();
      }
      else if (selectedTool is LineTool) {
        if (LineCurve.editable(selectedTool)) {
          _drawCurve(selectedTool, color, width, localPosition);
        } else {
          addLinePointsToActiveStroke(selectedTool, color, PointModel(pos: localPosition, width: width));
        }
        _live.changed();
      }
      if (selectedTool is LaserTool) {
        //if pen (selectedTool==0)is selected
        _laser.addPoint(selectedTool.color, PointModel(pos: localPosition, width: selectedTool.width), selectedTool);

      }



      else if (selectedTool is SelectionTool && selectionActive==false) {
        if (selectionStrokes.isEmpty) {
          _selectionColor = selectedTool.selectionColor;
          _selectionControlColor = selectedTool.controlColor;
        }
        addPointsToSelectionStrokes(_selectionColor, PointModel(pos : localPosition, width: 0.3), selectedTool);
        setState(() {});

      }
      else if (selectedTool is SelectionTool && selectionActive==true) {
        // Only the live layer and the outline repaint (no page widget rebuild per move, R10-03).
        handleSelectionAction(localPosition);
        _live.changed();


      }

    }

  }



  Future<void> _pointerUp(PointerEvent event) async {
    if (event.pointer == _curveDragPointer) {
      _curveDrag = null;
      _curveDragPointer = null;
      return;
    }
    if (event.pointer == _swallowedPointer) {
      _swallowedPointer = null;
      return;
    }


    activePointers.remove(event.pointer);
    if (event.pointer == _holdPointer) {
      _cancelHold();
      _shapeSnapped = false;
    }

    final setup = ref.read(editorSetupProvider.select((setup) => setup[editorIndex]));
    final selectedTool = setup.tools[setup.toolIndex];


    _applySelectionTransform();           //end of a move / rotation: into the points

    oldPosition=Offset(0,0);
    selectionOperation = -1;


    if (event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus || event.pressure!=variableWidth) {

      final curve = _curve;
      if (curve != null && !_curveOpen && selectedTool is LineTool) {
        // Drawing ended: the curve stays open with its handles (a mere tap draws nothing).
        if (curve.length < 0.5) {
          _curve = null;
          activeStrokes = [];
        } else {
          _curveOpen = true;
        }
        setState(() {});
      }
      else if (activeStrokes.isNotEmpty && selectedTool is PenTool && selectedTool.scratchToErase && _scratchErase()) {
        // the scribble erased what it covered and is not drawn
      }
      else if (activeStrokes.isNotEmpty && (selectedTool is PenTool || selectedTool is ShapeTool || selectedTool is LineTool)) {
        final committed = activeStrokes;
        pendingStrokes = [...pendingStrokes, ...committed];
        activeStrokes = [];
        unawaited(ref.read(documentProvider(docID).notifier).modifyElements(pageID, committed, [], [], []).whenComplete(() {
          if (!mounted) return;
          setState(() => pendingStrokes = [for (final s in pendingStrokes) if (!committed.contains(s)) s]);
        }));
      }
      else if ((erasedImages.isNotEmpty || erasedStrokes.isNotEmpty || erasedTexts.isNotEmpty) && selectedTool is EraserTool) {
        Set<int>idsToRemove = erasedStrokes.map((s) => s.strokeID).toSet();
        _eraserPosition = null;
        if (_erasePieces.isNotEmpty || selectedTool.partial) {
          // The pieces stay in the live layer until the change is rendered (the await).
          final (pieces, indexes) = _placePieces(idsToRemove);
          await ref.read(documentProvider(docID).notifier).modifyElements(pageID, pieces, [], idsToRemove.toList(), erasedImages,
              addStrokeIndexes: indexes, removeTexts: erasedTexts);
          _erasePieces = [];
        } else {
          await ref.read(documentProvider(docID).notifier).modifyElements(pageID, [], [], idsToRemove.toList(), erasedImages, removeTexts: erasedTexts);
        }
        erasedImages = [];
        erasedTexts = [];
        erasedStrokes =[];
      }

      if (_laser.strokes.isNotEmpty && selectedTool is LaserTool) {
        _laser.finish(selectedTool.color, selectedTool);

      }




      else if(selectionStrokes.isNotEmpty && selectionActive == false && selectionStrokes.last.points.isNotEmpty){


        // Looked up by ID: pageIndex is a position in the whole document, pages only holds the loaded window.
        final page = ref.read(documentProvider(docID)).pages.firstWhere((p) => p.pageID == pageID);
        final strokes = page.strokes;
        final images = page.images;

        final Rect selectionBounds = selectionStrokes.last.getStrokeBounds();
        Rect selectionHighlight = Rect.fromLTRB(0, 0, 0, 0);

        final setup = ref.read(editorSetupProvider.select((setup) => setup[editorIndex]));
        final lasso = Lasso([for (final p in selectionStrokes.last.points) p.pos]);

        for (int i = 0; i<strokes.length; i++) {

          Rect strokeBounds = strokes[i].getStrokeBounds();

          if (!selectionBounds.overlaps(strokeBounds)) {
            continue;
          }

          if(setup.selectionMode==false && lasso.inside(strokes[i])) {
            erasedStrokes.add(strokes[i]);
            activeStrokes.add(strokes[i]);
            selectionHighlight=adjustSelectionHighlight(selectionHighlight, strokeBounds);
          }
          else if (setup.selectionMode==true && lasso.touches(strokes[i])){
            erasedStrokes.add(strokes[i]);
            activeStrokes.add(strokes[i]);
            selectionHighlight=adjustSelectionHighlight(selectionHighlight, strokeBounds);
          }

        }

        for(final img in images){


          Rect imgBounds = Rect.fromLTWH(img.position.dx, img.position.dy, img.width, img.height);


          if (!selectionBounds.overlaps(imgBounds)){
            continue;
          }

          // the image's outline, closed
          final imgStroke = Stroke(color: Colors.white, width: 0, points: [PointModel(pos: img.position, width:  0), PointModel(pos: img.position+Offset(0, img.height), width:  0), PointModel(pos: img.position+Offset(img.width, img.height), width:  0), PointModel(pos: img.position+Offset(img.width, 0), width:  0), PointModel(pos: img.position, width:  0),]);

          if(setup.selectionMode==false && lasso.inside(imgStroke)) {
            activeImages.add(img);
            erasedImages.add(img);
            selectionHighlight=adjustSelectionHighlight(selectionHighlight, imgBounds);
          }
          else if (setup.selectionMode==true && lasso.touches(imgStroke)){
            activeImages.add(img);
            erasedImages.add(img);
            selectionHighlight=adjustSelectionHighlight(selectionHighlight, imgBounds);
          }
        }


        for (final text in page.texts) {
          final textBounds = text.bounds;
          if (!selectionBounds.overlaps(textBounds)) continue;
          final corners = text.corners;
          final outline = Stroke(color: Colors.white, width: 0, points: [for (final c in [...corners, corners.first]) PointModel(pos: c, width: 0)]);
          if (setup.selectionMode ? lasso.touches(outline) : lasso.inside(outline)) {
            activeTexts.add(text);
            selectionHighlight = adjustSelectionHighlight(selectionHighlight, textBounds);
          }
        }

        selectionStrokes.last.points.clear();
        if(activeStrokes.isNotEmpty || activeImages.isNotEmpty || activeTexts.isNotEmpty){

          selectionStrokes.last.points.add(PointModel(pos: selectionHighlight.topLeft, width: 0.3));
          selectionStrokes.last.points.add(PointModel(pos: selectionHighlight.bottomLeft, width: 0.3));
          selectionStrokes.last.points.add(PointModel(pos: selectionHighlight.bottomRight, width: 0.3));
          selectionStrokes.last.points.add(PointModel(pos: selectionHighlight.topRight, width: 0.3));
          selectionActive = true;

        }
        else {
          selectionStrokes = [];
          _returnToPreviousTool(selectedTool);      // the lasso caught nothing: the selection is over
        }



      }


      setState(() {
        newStroke = true;
        _eraserPosition = null;
      });

      if (_erasing && selectedTool is EraserTool) _returnToPreviousTool(selectedTool);
      _erasing = false;


    }

  }



  Future<void> handleSelectionStart(PointerEvent event, Tool tool) async {

    Offset pointer = event.localPosition;
    if (event.kind == PointerDeviceKind.touch){
      return;
    }


    final stroke = selectionStrokes.first;

    final p0 = stroke.points[0].pos;
    final p1 = stroke.points[1].pos;
    final p2 = stroke.points[2].pos;
    final p3 = stroke.points[3].pos;

    const double hitRadius = 3;

    Offset rotatePointer = p0-(p0-p1)/4+(p3-p0)/2;              //when changing this also change the detection area in selection_drawer (search for line with same formula)



    Rect rect = Rect.fromPoints(p0, p2);

    Rect menuRect = stroke.getStrokeBounds();
    Rect sideMenu = Rect.fromLTWH(menuRect.right+3, menuRect.top+5, 6, 19);





    if (tool is SelectionTool){

    }
    if ((pointer - rotatePointer).distance < hitRadius && (tool is SelectionTool)) {
      selectionOperation = 1;         //rotating selection
      lastDistance = null;
      scaleCenter = null;
      lastVector = null;
    }
    else if(((pointer - p0).distance < hitRadius || (pointer - p1).distance < hitRadius || (pointer - p2).distance < hitRadius || (pointer - p3).distance < hitRadius) && (tool is SelectionTool)){
      lastVector = null;
      selectionOperation = 2;           //scaling selection

    }
    else if (tool is SelectionTool && selectionSideHandles(stroke).any((h) => (pointer - h.position).distance < hitRadius)) {
      // side handle: scaling along one axis of the selection rectangle (R10-03)
      final handle = selectionSideHandles(stroke).firstWhere((h) => (pointer - h.position).distance < hitRadius);
      selectionOperation = 3;
      _scaleAxis = handle.axis;
      scaleCenter = null;
      _lastAlong = null;
    }
    else if (rect.contains(pointer)  && (tool is SelectionTool)) {
      selectionOperation = 0;       //moving selection
      lastDistance = null;
      scaleCenter = null;
      lastVector = null;
    }
    else if (sideMenu.contains(pointer)  && (tool is SelectionTool)) {
      selectionOperation = -1;
      lastDistance = null;
      scaleCenter = null;
      lastVector = null;
    }
    else {
      // Back to the previous tool (before the await, while the pen is still down): this touch
      // only ends the selection, its moves draw nothing with that tool (with the selection tool
      // staying, a drag still starts a new lasso).
      if (_returnToPreviousTool(tool)) _swallowedPointer = event.pointer;

      List<int>erasedStrokeIDs = erasedStrokes.map((s) => s.strokeID).toList();

      List<ImageModel> copiedAddedImages = [];
      for (final i in activeImages) {
        copiedAddedImages.add(i);
      }

      await ref.read(documentProvider(docID).notifier).modifyElements(pageID, activeStrokes, copiedAddedImages, erasedStrokeIDs, erasedImages,
          addTexts: activeTexts);


      oldPosition = Offset(0,0);
      selectionOperation = -1;
      selectionActive = false;
      selectionStrokes = [];
      erasedStrokes = [];
      activeStrokes = [];
      lastDistance = null;
      scaleCenter = null;
      activeImages = [];
      erasedImages = [];
      activeTexts = [];
      // Rebuild so DrawerWidget sees the cleared lists (the mesh renderer would keep the
      // selected strokes hidden otherwise).
      if (mounted) setState(() {});


    }


    if(selectionOperation==0 || selectionOperation==1 || selectionOperation==2 || selectionOperation==3) {


      for(final image in activeImages){
        rememberActiveImages.add(image);
      }
      for(final stroke in activeStrokes) {
        rememberActiveStrokes.add(stroke);
      }
      // The drag starts here, so its first move isn't lost (it used to only set the start).
      final canvasBox = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
      if (canvasBox != null && selectionOperation != 2 && selectionOperation != 3) oldPosition = canvasBox.globalToLocal(event.position);
      final axis = _scaleAxis;
      if (canvasBox != null && selectionOperation == 3 && axis != null) {
        final center = scaleCenter ??= selectionStrokes.last.getStrokeBounds().center;
        final start = canvasBox.globalToLocal(event.position) - center;
        _lastAlong = start.dx * axis.dx + start.dy * axis.dy;
      }
      // Once per drag: hides the selection menu (moves themselves don't rebuild, R10-03).
      if (mounted) setState(() {});
    }

  }



  void handleSelectionAction(Offset currentPosition){

    if (selectionOperation==0) {
      moveSelection(currentPosition);
    }
    else if(selectionOperation==1){
      rotateSelection(currentPosition);
    }
    else if(selectionOperation==2){
      scaleSelectionXY(currentPosition);
    }
    else if(selectionOperation==3){
      scaleSelectionAxis(currentPosition);
    }


  }


  void moveSelection(Offset currentPosition) {

    if(oldPosition==Offset(0,0)){
      oldPosition=currentPosition;
    }
    final Offset delta=currentPosition-oldPosition;



    _transformSelection(Matrix4.translationValues(delta.dx, delta.dy, 0));
    activeImages = [for (final image in activeImages) image.copyWith(position: image.position + delta)];

    oldPosition = currentPosition;


  }


  double? lastDistance;
  Offset? scaleCenter;

  void rotateSelection(Offset currentPosition) {

    if(oldPosition==Offset(0,0)){
      oldPosition=currentPosition;
    }

    final Rect bounds = selectionStrokes.last.getStrokeBounds();
    final Offset center = bounds.center;

    final double newAngle = atan2(
      currentPosition.dy - center.dy,
      currentPosition.dx - center.dx,
    );

    final double oldAngle = atan2(
      oldPosition.dy - center.dy,
      oldPosition.dx - center.dx,
    );

    final double deltaAngle = newAngle - oldAngle;

    _transformSelection(Matrix4.translationValues(center.dx, center.dy, 0)
      ..rotateZ(deltaAngle)
      ..translate(-center.dx, -center.dy));
    activeImages = [for (final image in activeImages) image.copyWith(rotation: image.rotation + deltaAngle)];

    oldPosition = currentPosition;
  }

  /// Moves every point of the selected strokes and of the selection outline through [f].
  /// Builds new strokes: the selected strokes share their (immutable) points with the document.
  void _mapSelectionPoints(Offset Function(Offset pos) f) {
    List<PointModel> mapped(Stroke stroke) => [for (final p in stroke.points) p.copyWith(pos: f(p.pos))];
    activeStrokes = [for (final stroke in activeStrokes) stroke.copyWith(points: mapped(stroke))];
    final outline = selectionStrokes.last;
    selectionStrokes[selectionStrokes.length - 1] = outline.copyWith(points: mapped(outline));
  }

  Offset rotatePoint(Offset point, Offset center, double angle) {
    final dx = point.dx - center.dx;
    final dy = point.dy - center.dy;

    final cosA = cos(angle);
    final sinA = sin(angle);

    return Offset(
      center.dx + dx * cosA - dy * sinA,
      center.dy + dx * sinA + dy * cosA,
    );
  }

  void scaleSelection(Offset currentPosition) {



    scaleCenter ??= selectionStrokes.last.getStrokeBounds().center;
    final center = scaleCenter!;

    final distance = (currentPosition - center).distance;

    if (lastDistance == null) {
      lastDistance = distance;
      return;
    }

    final double scale = distance / lastDistance!;

    _mapSelectionPoints((pos) => scalePoint(pos, center, scale));

    lastDistance = distance;
  }


  Offset? lastVector;

  /// Side handle scaling (R10-03): the unit axis of the selection rectangle it scales along, and
  /// the pointer's last distance from the centre along it.
  Offset? _scaleAxis;
  double? _lastAlong;

  /// Scales the selection along [_scaleAxis] only, about its centre. Like the corner handles,
  /// strokes with per-point widths keep them; images are stretched through their corners.
  void scaleSelectionAxis(Offset currentPosition) {
    final axis = _scaleAxis;
    if (axis == null) return;
    scaleCenter ??= selectionStrokes.last.getStrokeBounds().center;
    final center = scaleCenter!;
    double along(Offset p) => (p - center).dx * axis.dx + (p - center).dy * axis.dy;

    final current = along(currentPosition);
    final last = _lastAlong;
    _lastAlong = current;
    if (last == null || last.abs() < 0.001) return;
    final k = current / last;

    Offset scaled(Offset p) => p + axis * (along(p) * (k - 1));
    activeStrokes = [
      for (final stroke in activeStrokes)
        if (stroke.width != -1) stroke.copyWith(width: max(stroke.width * sqrt(k.abs()), 0.001)) else stroke
    ];
    _mapSelectionPoints(scaled);
    activeImages = [
      for (final image in activeImages)
        () {
          final topLeft = scaled(image.position);
          final bottomRight = scaled(image.position + Offset(image.width, image.height));
          return image.copyWith(position: topLeft, width: bottomRight.dx - topLeft.dx, height: bottomRight.dy - topLeft.dy);
        }(),
    ];
    // Text boxes get wider or narrower along the box's own width (the text rewraps); the font stays.
    activeTexts = [
      for (final text in activeTexts)
        () {
          final boxAxis = Offset(cos(text.rotation), sin(text.rotation));
          final share = (boxAxis.dx * axis.dx + boxAxis.dy * axis.dy).abs();
          final factor = 1 + (k.abs() - 1) * share;
          return text.copyWith(position: scaled(text.position), width: max(text.width * factor, TextBoxModel.minWidth));
        }(),
    ];
  }

  void scaleSelectionXY(Offset currentPosition) {


    scaleCenter ??= selectionStrokes.last.getStrokeBounds().center;
    final center = scaleCenter!;

    final vector = currentPosition - center;

    if (lastVector == null) {
      lastVector = vector;
      return;
    }

    double scaleX = 1;
    double scaleY = 1;

    if (lastVector!.dx.abs() > 0.001) {
      scaleX = vector.dx / lastVector!.dx;
    }

    if (lastVector!.dy.abs() > 0.001) {
      scaleY = vector.dy / lastVector!.dy;
    }

    activeStrokes = [
      for (final stroke in activeStrokes)
        if (stroke.width != -1)
          stroke.copyWith(width: max((stroke.width*sqrt((scaleX*scaleY).abs())), 0.001))
        else
          stroke
    ];
    _mapSelectionPoints((pos) => scalePointXY(pos, center, scaleX, scaleY));

    activeImages = [
      for (final image in activeImages)
        () {
          final topLeft = scalePointXY(image.position, center, scaleX, scaleY);
          final bottomRight = scalePointXY(image.position + Offset(image.width, image.height), center, scaleX, scaleY);
          return image.copyWith(position: topLeft, width: bottomRight.dx - topLeft.dx, height: bottomRight.dy - topLeft.dy);
        }(),
    ];
    // Text boxes scale as a whole (font and width) by the mean factor.
    final factor = sqrt((scaleX * scaleY).abs());
    activeTexts = [
      for (final text in activeTexts)
        text.copyWith(position: scalePointXY(text.position, center, scaleX, scaleY),
            width: max(text.width * factor, TextBoxModel.minWidth), fontSize: max(text.fontSize * factor, 0.5)),
    ];

    lastVector = vector;

  }

  Offset scalePoint(Offset point, Offset center, double scale) {
    final dx = point.dx - center.dx;
    final dy = point.dy - center.dy;

    return Offset(
      center.dx + dx * scale,
      center.dy + dy * scale,
    );
  }


  Offset scalePointXY(Offset point, Offset center, double scaleX, double scaleY) {
    final dx = point.dx - center.dx;
    final dy = point.dy - center.dy;

    return Offset(
      center.dx + dx * scaleX,
      center.dy + dy * scaleY,
    );
  }












  Rect adjustSelectionHighlight(Rect a, Rect b) {

    final left = a.left < b.left ? a.left : b.left;
    final top = a.top < b.top ? a.top : b.top;
    final right = a.right > b.right ? a.right : b.right;
    final bottom = a.bottom > b.bottom ? a.bottom : b.bottom;

    if (a == Rect.fromLTRB(0, 0, 0, 0)) {
      return b;
    }
    else {
      return Rect.fromLTRB(left, top, right, bottom);
    }


  }




  Future<void> deleteSelection() async {
    final idsToRemove = activeStrokes.map((s) => s.strokeID).toList();

    await ref.read(documentProvider(docID).notifier).modifyElements(pageID, [], [], idsToRemove.toList(), activeImages,
        removeTexts: activeTexts);

    eraserUsed = false;
    _returnToPreviousTool(ref.read(editorSetupProvider.select((s) => s[editorIndex].tools[s[editorIndex].toolIndex])));


    activeImages = [];
    activeTexts = [];
    selectionActive = false;
    selectionStrokes = [];
    erasedStrokes = [];
    activeStrokes = [];

    WidgetsBinding.instance.addPostFrameCallback((_) {            //TODO this is really funky there has to be a better way
      setState(() {

      });
    });

  }

  Future<void> copySelection() async {

    selectionOperation = -1;

    activeStrokes = activeStrokes.map((s) => s.copy()).toList();
    erasedStrokes = [];

    activeImages = activeImages.map((s) => s.copy()).toList();
    erasedImages = [];

    activeTexts = activeTexts.map((t) => t.copy()).toList();     //added to the page when the selection ends



    oldPosition = Offset(1,1);
    moveSelection(Offset(3,3));
    oldPosition = Offset(0,0);

    await ref.read(documentProvider(docID).notifier).modifyElements(pageID, [], activeImages, [], []);


    lastDistance = null;
    scaleCenter = null;


  }

  void colorSelection(WidgetRef ref) async {       //TODO IMPLEMENT ME
    print("page_widget: color");
    final color = ref.read(editorSetupProvider)[editorIndex].colors[ref.read(editorSetupProvider)[editorIndex].colorIndex];
    activeStrokes = [for (final s in activeStrokes) s.copyWith(color: color)];
    activeTexts = [for (final t in activeTexts) t.copyWith(color: color)];
    setState(() {});
  }



  /// Width from pen pressure, at most 0.1 mm away from the previous point's width (the fountain
  /// pen's rule; used by the pencil).
  double _pressureWidth(double width, double pressure) {
    var w = width * pressure * 1.5;
    final previous = _lastFixedPoint;
    if (previous != null) {
      final last = previous.width;
      w = w.clamp(last - 0.1, last + 0.1);
    }
    return max(0.05, w);
  }

  /// Whether the last point of the stroke being drawn is the pen tip: a position closer than the
  /// minimum gap to the point before it, replaced by the next one. So the stroke always reaches
  /// the pen, and ends exactly where it was lifted.
  bool _tipProvisional = false;

  /// The last point of the stroke being drawn that stays (not the provisional tip).
  PointModel? get _lastFixedPoint {
    if (activeStrokes.isEmpty) return null;
    final points = activeStrokes.last.points;
    if (_tipProvisional && points.length >= 2) return points[points.length - 2];
    return points.isEmpty ? null : points.last;
  }

  void addPointsToActiveStrokes(Color color, PointModel point, {StrokeInk ink = StrokeInk.pen}) {
    if(activeStrokes.isEmpty) {
      activeStrokes = [];
      activeStrokes.add(Stroke(color: color, width: -1, points: [point], ink: ink));
      _tipProvisional = false;
      return;
    }
    final points = activeStrokes.last.points;
    if (_tipProvisional) {
      points.removeLast();
      _tipProvisional = false;
    }
    // points closer than a minimum gap only move the tip; the next one replaces them
    if ((point.pos - points.last.pos).distance <= points.last.width * 0.1) _tipProvisional = true;
    points.add(point);
  }

  /// An eraser stroke is being drawn (set while erasing, cleared at pen-up).
  bool _erasing = false;

  /// After erasing or when a selection ends: back to the tool used before, if [tool] asks for it.
  /// True if it does.
  bool _returnToPreviousTool(Tool tool) {
    final back = switch (tool) {
      EraserTool(:final returnToPrevious) => returnToPrevious,
      SelectionTool(:final returnToPrevious) => returnToPrevious,
      _ => false,
    };
    if (back) unawaited(ref.read(editorSetupProvider.notifier).returnToPreviousTool(editorIndex));
    return back;
  }

  /// Scratch to erase at pen-up: if the stroke just drawn is a scribble over page strokes, removes
  /// them (one undo step) and drops the scribble. False if it is ordinary ink.
  bool _scratchErase() {
    if (activeStrokes.length != 1) return false;
    final scribble = activeStrokes.single;
    if (scribble.kind != StrokeKind.freehand || scribble.points.isEmpty) return false;
    final page = ref.read(documentProvider(docID)).pages.firstWhere((p) => p.pageID == pageID);
    final width = scribble.points.map((p) => p.width).reduce((a, b) => a + b) / scribble.points.length;
    final scratched = scratchedStrokes([for (final p in scribble.points) p.pos], width, page.strokes);
    if (scratched == null) return false;
    activeStrokes = [];
    // hidden right away; shown again (as nothing) once the document has the change
    erasedStrokes = [...erasedStrokes, ...scratched];
    setState(() {});
    HapticFeedback.lightImpact();
    unawaited(ref.read(documentProvider(docID).notifier)
        .modifyElements(pageID, [], [], [for (final s in scratched) s.strokeID], [])
        .whenComplete(() {
      if (!mounted) return;
      setState(() => erasedStrokes = [for (final s in erasedStrokes) if (!scratched.contains(s)) s]);
    }));
    return true;
  }

  /// Restarts the hold timer of shape recognition unless the pen still rests near where it stopped.
  void _watchHold(int pointer, Offset pos) {
    final anchor = _holdAnchor;
    if (_holdTimer != null && anchor != null && pointer == _holdPointer && (pos - anchor).distance < _holdSlop) return;
    _holdTimer?.cancel();
    _holdAnchor = pos;
    _holdPointer = pointer;
    _holdTimer = Timer(_holdDuration, _snapToShape);
  }

  void _cancelHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdAnchor = null;
    _holdPointer = null;
  }

  /// The pen rested: replaces the stroke being drawn by the shape it resembles, if any. The
  /// shape is committed like any stroke when the pen is lifted (one undo step).
  void _snapToShape() {
    _holdTimer = null;
    if (!mounted || !activePointers.contains(_holdPointer) || activeStrokes.isEmpty || selectionActive) return;
    final stroke = activeStrokes.last;
    if (stroke.points.length < 2) return;
    final shape = recognizeShape([for (final p in stroke.points) p.pos]);
    if (shape == null) return;
    // one even width: pressure changes along the drawing would look odd on a clean shape
    final width = stroke.points.map((p) => p.width).reduce((a, b) => a + b) / stroke.points.length;
    activeStrokes[activeStrokes.length - 1] = Stroke(
      color: stroke.color,
      width: -1,
      strokeID: stroke.strokeID,
      ink: stroke.ink,
      kind: shape.smooth ? StrokeKind.freehand : StrokeKind.shape,
      points: [for (final p in shape.points) PointModel(pos: p, width: width)],
    );
    _shapeSnapped = true;
    HapticFeedback.lightImpact();
    _live.changed();
  }

  void addPointsToSelectionStrokes(Color color, PointModel point, SelectionTool tool) {
    if(selectionStrokes.isEmpty) {
      selectionStrokes = [];
      selectionStrokes.add(Stroke(color: color, width: -1, points: [point]));

      if (tool.shape==SelectionShape.rect){
        for (int i = 0; i<4; i++){
          selectionStrokes.last.points.add(PointModel(pos: point.pos, width: point.width));      //needs to be this way because of copy and reference
        }
      }
      
    }
    else {
      if (tool.shape==SelectionShape.lasso){
        if ((point.pos-selectionStrokes.last.points.last.pos).distance > selectionStrokes.last.width*0.05){
          selectionStrokes.last.points.add(point);

        }
      }
      else if (tool.shape==SelectionShape.rect){
        if ((point.pos-selectionStrokes.last.points.last.pos).distance > selectionStrokes.last.points.first.width*5){               //only add new point when the gap exceeds a minimum distance
          selectionStrokes.last.points[1] = selectionStrokes.last.points[1].copyWith(pos: Offset(selectionStrokes.last.points[1].pos.dx, point.pos.dy));
          selectionStrokes.last.points[2] = selectionStrokes.last.points[2].copyWith(pos: point.pos);
          selectionStrokes.last.points[3] = selectionStrokes.last.points[3].copyWith(pos: Offset(point.pos.dx, selectionStrokes.last.points[3].pos.dy));
        }
      }

    }


  }


  Offset initialPosition = Offset(0,0);

  void addShapePointsToActiveStroke(ShapeTool tool, Color color, PointModel point) {
    final grid = tool.gridSize;



    if(activeStrokes.isEmpty) {
      activeStrokes = [];
      initialPosition = point.pos;
      activeStrokes.add(Stroke(color: color, width: -1, points: [point], kind: StrokeKind.shape));       //straight segments, sharp corners

      if(tool.shape == ShapeShape.line) activeStrokes.last.points.addAll([point, point]);
      if(tool.shape == ShapeShape.arrow) activeStrokes.last.points.addAll([point, point, point, point, point]);
      if(tool.shape == ShapeShape.rect) activeStrokes.last.points.addAll([point, point, point, point]);
      if(tool.shape == ShapeShape.triangle) activeStrokes.last.points.addAll([point, point, point]);
      if(tool.shape == ShapeShape.pentagon) activeStrokes.last.points.addAll([point, point, point, point, point]);
      if(tool.shape == ShapeShape.hexagon) activeStrokes.last.points.addAll([point, point, point, point, point, point]);
      if(tool.shape == ShapeShape.octagon) activeStrokes.last.points.addAll([point, point, point, point, point, point , point, point]);

    }
    else if ((point.pos-activeStrokes.last.points.last.pos).distance > activeStrokes.last.points.last.width*0.1 && tool.shapeOrigin == ShapeOrigin.corner){               //only add new point when the gap exceeds a minimum distance
      if(tool.shape == ShapeShape.line) {
        activeStrokes.last.points.last = point;
      } else if(tool.shape == ShapeShape.arrow) {
        activeStrokes.last.points[2] = point;
        activeStrokes.last.points[4] = point;


        final dir = activeStrokes.last.points[2].pos - activeStrokes.last.points[0].pos;
        final length = dir.distance;
        final unit = Offset(dir.dx / length, dir.dy / length);
        final normal = Offset(-unit.dy, unit.dx);
        double arrowLength = 5*point.width;
        double arrowWidth = 5*point.width;
        final base = activeStrokes.last.points[2].pos - unit * arrowLength;
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: base + normal * arrowWidth);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: base - normal * arrowWidth);
      }
      else if(tool.shape == ShapeShape.rect) {
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: Offset(activeStrokes.last.points[1].pos.dx, point.pos.dy));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: point.pos);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: Offset(point.pos.dx, activeStrokes.last.points[3].pos.dy) );
      }
      else if(tool.shape == ShapeShape.circle) {
        Stroke newStroke = Stroke(color: activeStrokes.last.color, width: -1, strokeID: activeStrokes.last.strokeID, points: []);
        final radius = (point.pos-initialPosition).distance/2;
        double step = atan(2/radius).abs();

        double a = (point.pos.dx-initialPosition.dx)/2;
        double b = (point.pos.dy-initialPosition.dy)/2;

        if (tool.snapToGrid) {
          a = (a/grid).roundToDouble()*grid;
          b= (b/grid).roundToDouble()*grid;
          initialPosition = Offset((initialPosition.dx/grid).roundToDouble()*grid, (initialPosition.dy/grid).roundToDouble()*grid);
          point = point.copyWith(pos: Offset((point.pos.dx/grid).roundToDouble()*grid, (point.pos.dy/grid).roundToDouble()*grid));
        }

        if(2*pi/step<30) step=2*pi/30;

        for(double i = 0; i<2*pi; i=i+step) {
          newStroke.points.add(PointModel(pos: initialPosition+(point.pos-initialPosition)/2+Offset(a*sin(i), b*cos(i)), width: point.width));
        }
        newStroke.points.add(PointModel(pos: newStroke.points.first.pos, width: point.width));

        activeStrokes.last = newStroke;

      }
      else if(tool.shape == ShapeShape.triangle) {
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: Offset(point.pos.dx, activeStrokes.last.points[0].pos.dy));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: Offset((point.pos-(point.pos-activeStrokes.last.points[0].pos)/2).dx, (activeStrokes.last.points[0].pos-activeStrokes.last.points[0].pos+point.pos).dy));
      }
      else if(tool.shape == ShapeShape.pentagon) {
        final middlePoint = initialPosition+(point.pos-initialPosition)/2;
        final dx = (point.pos-middlePoint).dx;
        final dy = (point.pos-middlePoint).dy;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: middlePoint+Offset(0, -dy));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*1/5), -dy*cos(2*pi*1/5)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*2/5), -dy*cos(2*pi*2/5)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*3/5), -dy*cos(2*pi*3/5)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*4/5), -dy*cos(2*pi*4/5)));
      }
      else if(tool.shape == ShapeShape.hexagon) {
        final middlePoint = initialPosition+(point.pos-initialPosition)/2;
        final dx = (point.pos-middlePoint).dx;
        final dy = (point.pos-middlePoint).dy;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: middlePoint+Offset(dx*sin(2*pi/12), dy*cos(2*pi/12)));
        activeStrokes.last.points[6] = activeStrokes.last.points[6].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*3/12), dy*cos(2*pi*3/12)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*5/12), dy*cos(2*pi*5/12)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*7/12), dy*cos(2*pi*7/12)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*9/12), dy*cos(2*pi*9/12)));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*11/12), dy*cos(2*pi*11/12)));
      }
      else if(tool.shape == ShapeShape.octagon) {
        final middlePoint = initialPosition+(point.pos-initialPosition)/2;
        final dx = (point.pos-middlePoint).dx;
        final dy = (point.pos-middlePoint).dy;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: middlePoint+Offset(dx*sin(2*pi/16), dy*cos(2*pi/16)));
        activeStrokes.last.points[8] = activeStrokes.last.points[8].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*3/16), dy*cos(2*pi*3/16)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*5/16), dy*cos(2*pi*5/16)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*7/16), dy*cos(2*pi*7/16)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*9/16), dy*cos(2*pi*9/16)));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*11/16), dy*cos(2*pi*11/16)));
        activeStrokes.last.points[6] = activeStrokes.last.points[6].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*13/16), dy*cos(2*pi*13/16)));
        activeStrokes.last.points[7] = activeStrokes.last.points[7].copyWith(pos: middlePoint+Offset(dx*sin(2*pi*15/16), dy*cos(2*pi*15/16)));
      }

    }
    else if((point.pos-activeStrokes.last.points.last.pos).distance > activeStrokes.last.points.last.width*0.1 && tool.shapeOrigin == ShapeOrigin.center) {
      if(tool.shape == ShapeShape.line) {
        activeStrokes.last.points.last = point;
        activeStrokes.last.points.first = PointModel(pos: point.pos-(point.pos-activeStrokes.last.points[1].pos)*2, width: point.width);
      }
      else if (tool.shape ==ShapeShape.arrow) {
        activeStrokes.last.points[2] = point;
        activeStrokes.last.points[4] = point;

        final dir = activeStrokes.last.points[2].pos - activeStrokes.last.points[0].pos;
        final length = dir.distance;
        final unit = Offset(dir.dx / length, dir.dy / length);
        final normal = Offset(-unit.dy, unit.dx);
        double arrowLength = 5*point.width;
        double arrowWidth = 5*point.width;
        final base = activeStrokes.last.points[2].pos - unit * arrowLength;
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: base + normal * arrowWidth);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: base - normal * arrowWidth);
        activeStrokes.last.points.first = PointModel(pos: point.pos-(point.pos-activeStrokes.last.points[1].pos)*2, width: point.width);
      }
      else if(tool.shape == ShapeShape.rect) {
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: activeStrokes.last.points[0].pos-point.pos+activeStrokes.last.points[2].pos);
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: Offset(activeStrokes.last.points[0].pos.dx, point.pos.dy));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: point.pos);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: Offset(point.pos.dx, activeStrokes.last.points[0].pos.dy) );
      }
      else if(tool.shape == ShapeShape.circle) {
        Stroke newStroke = Stroke(color: activeStrokes.last.color, width: -1, strokeID: activeStrokes.last.strokeID, points: []);
        double radius = (point.pos-initialPosition).distance;

        double step = atan(2/radius).abs();

        if(2*pi/step<30) step=2*pi/30;


        if (tool.snapToGrid) {
          radius = (radius/grid).roundToDouble()*grid;
          initialPosition = Offset((initialPosition.dx/grid).roundToDouble()*grid, (initialPosition.dy/grid).roundToDouble()*grid);
          point = point.copyWith(pos: Offset((point.pos.dx/grid).roundToDouble()*grid, (point.pos.dy/grid).roundToDouble()*grid));
        }

        for(double i = 0; i<2*pi; i=i+step) {newStroke.points.add(PointModel(pos: initialPosition+Offset(radius*sin(i), radius*cos(i)), width: point.width));}
        newStroke.points.add(PointModel(pos: newStroke.points.first.pos, width: point.width));
        activeStrokes.last = newStroke;

      }
      else if(tool.shape == ShapeShape.triangle) {


        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: Offset((activeStrokes.last.points[0].pos-point.pos+activeStrokes.last.points[1].pos).dx, (activeStrokes.last.points[0].pos+point.pos-activeStrokes.last.points[1].pos).dy));

        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: Offset(activeStrokes.last.points[2].pos.dx, (activeStrokes.last.points[2].pos-point.pos+activeStrokes.last.points[1].pos).dy));
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: point.pos);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: activeStrokes.last.points[0].pos);

      }
      else if(tool.shape == ShapeShape.pentagon) {
        final radius = (point.pos-initialPosition).distance;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: initialPosition+Offset(0, -radius));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*1/5), -radius*cos(2*pi*1/5)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*2/5), -radius*cos(2*pi*2/5)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*3/5), -radius*cos(2*pi*3/5)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*4/5), -radius*cos(2*pi*4/5)));
      }
      else if(tool.shape == ShapeShape.hexagon) {
        final radius = (point.pos-initialPosition).distance;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: initialPosition+Offset(radius*sin(2*pi/12), radius*cos(2*pi/12)));
        activeStrokes.last.points[6] = activeStrokes.last.points[6].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*3/12), radius*cos(2*pi*3/12)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*5/12), radius*cos(2*pi*5/12)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*7/12), radius*cos(2*pi*7/12)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*9/12), radius*cos(2*pi*9/12)));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: initialPosition+Offset(radius*sin(2*pi*11/12), radius*cos(2*pi*11/12)));
      }
      else if(tool.shape == ShapeShape.octagon) {
        final middlePoint = initialPosition;
        final radius = (point.pos-initialPosition).distance;
        activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: middlePoint+Offset(radius*sin(2*pi/16), radius*cos(2*pi/16)));
        activeStrokes.last.points[8] = activeStrokes.last.points[8].copyWith(pos: activeStrokes.last.points[0].pos);
        activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*3/16), radius*cos(2*pi*3/16)));
        activeStrokes.last.points[2] = activeStrokes.last.points[2].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*5/16), radius*cos(2*pi*5/16)));
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*7/16), radius*cos(2*pi*7/16)));
        activeStrokes.last.points[4] = activeStrokes.last.points[4].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*9/16), radius*cos(2*pi*9/16)));
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*11/16), radius*cos(2*pi*11/16)));
        activeStrokes.last.points[6] = activeStrokes.last.points[6].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*13/16), radius*cos(2*pi*13/16)));
        activeStrokes.last.points[7] = activeStrokes.last.points[7].copyWith(pos: middlePoint+Offset(radius*sin(2*pi*15/16), radius*cos(2*pi*15/16)));
      }
    }



    if (tool.snapToGrid) {

      if (tool.shape==ShapeShape.line || tool.shape==ShapeShape.rect || tool.shape==ShapeShape.triangle) {
        for (int i = 0; i<activeStrokes.last.points.length;i++) {
          activeStrokes.last.points[i] = activeStrokes.last.points[i].copyWith(pos: Offset((activeStrokes.last.points[i].pos.dx/grid).roundToDouble()*grid, (activeStrokes.last.points[i].pos.dy/grid).roundToDouble()*grid));
        }
      }

    }



  }

  /// Draws a line tool curve (ET-03) from where the pen went down to [pos].
  // ============================================================
  // Text tool
  // ============================================================

  /// Page position (mm) of a pointer event.
  Offset? _pagePosition(PointerEvent event) {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.globalToLocal(event.position);
  }

  /// A touch on the page while typing or with the text tool: one outside the open text box closes
  /// it (its field takes touches inside). What the touch opens is decided at its up, so scrolling
  /// with a finger still works.
  void _textPointerDown(PointerEvent event) {
    _textPointer = event.pointer;
    _textDown = event.position;
    _textClosedOnDown = false;
    if (_editingText != null) {
      _textClosedOnDown = true;
      _commitText();
    }
  }

  void _textPointerUp(PointerEvent event) {
    _textPointer = null;
    final setup = ref.read(editorSetupProvider)[editorIndex];
    final tool = setup.tools[setup.toolIndex];
    if (tool is! TextTool || (event.position - _textDown).distance > _tapSlop || _editingText != null) return;
    final pos = _pagePosition(event);
    if (pos == null) return;
    final page = ref.read(documentProvider(docID)).loadedPage(pageID);
    if (page == null) return;
    // A tap on a text box opens it; a tap elsewhere opens a new one, unless it closed one.
    final hit = page.texts.reversed.where((t) => t.contains(pos, slop: 1)).firstOrNull;
    if (hit != null) {
      _openText(hit, isNew: false, cursorAt: pos);
    } else if (!_textClosedOnDown) {
      final fontSize = TextBoxModel.pointsToMm(tool.fontSize);
      // the tap marks the middle of the first line; the box reaches to 10 mm before the right edge
      final position = Offset(pos.dx, max(0, pos.dy - fontSize * TextBoxModel.lineHeight / 2));
      final width = max(TextBoxModel.minWidth, page.pageWidth - 10 - position.dx);
      _openText(TextBoxModel(position: position, width: width, text: '', fontSize: fontSize,
          color: setup.colors[setup.colorIndex]), isNew: true);
    }
  }

  /// Opens [text] for typing, with the cursor at [cursorAt] (page position) or at the end.
  void _openText(TextBoxModel text, {required bool isNew, Offset? cursorAt}) {
    _textController.text = text.text;
    final offset = cursorAt == null
        ? text.text.length
        : text.painter.getPositionForOffset(text.toLocal(cursorAt)).offset;
    _textController.selection = TextSelection.collapsed(offset: offset);
    setState(() {
      _editingText = text;
      _textOriginal = text;
      _textIsNew = isNew;
      _textScale = _screenScale();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editingText?.textID == text.textID) _textFocus.requestFocus();
    });
  }

  /// What closing the box opened as [original], shown as [shown] (maybe recoloured), with [text]
  /// changes: the box to add (or to replace the original) and the box to remove. An emptied box is
  /// removed; an unchanged one changes nothing.
  static (TextBoxModel?, TextBoxModel?) _textResult(TextBoxModel original, TextBoxModel shown, String text, bool isNew) {
    if (text.trim().isEmpty) return (null, isNew ? null : original);
    if (!isNew && text == original.text && shown.color == original.color) return (null, null);
    return (shown.copyWith(text: text), null);
  }

  /// Closes the open text box: its text goes into the document (one undo step).
  Future<void> _commitText() async {
    final editing = _editingText;
    if (editing == null || _textCommitting) return;
    _textCommitting = true;
    if (_textFocus.hasFocus) _textFocus.unfocus();
    final (add, remove) = _textResult(_textOriginal ?? editing, editing, _textController.text, _textIsNew);
    try {
      if (add != null || remove != null) {
        await _documentNotifier.modifyElements(pageID, [], [], [], [], addTexts: [?add], removeTexts: [?remove]);
      }
    } finally {
      _textCommitting = false;
      if (mounted && identical(_editingText, editing)) setState(() => _editingText = null);
    }
  }

  /// The field for typing into [text]: at the box's place, in its style, so the text looks the same
  /// while typing and on the page. Laid out in screen pixels ([_textScale] per mm) and scaled back
  /// into the page, so its handles and menu have their normal size.
  Widget _textField(TextBoxModel text) {
    final s = _textScale;
    const frame = 1.0;      //the box outline lies this far outside the text (mm)
    const cursorWidth = 2.0;
    // The field wraps its text this much before its right edge (RenderEditable's caret margin:
    // 1 pixel plus the cursor), so it gets that much more width; the lines then break where they
    // do on the page.
    const caretMargin = 1 + cursorWidth;
    final transform = Matrix4.translationValues(text.position.dx, text.position.dy, 0)
      ..rotateZ(text.rotation)
      ..translateByDouble(-frame, -frame, 0, 1)
      ..scaleByDouble(1 / s, 1 / s, 1, 1);
    return Positioned(
      left: 0,
      top: 0,
      width: (text.width + 2 * frame) * s + caretMargin,
      child: Transform(
        transform: transform,
        child: Container(
          padding: EdgeInsets.all((frame - 0.2) * s),
          decoration: BoxDecoration(border: Border.all(color: Colors.blue, width: 0.2 * s)),
          child: MediaQuery.withNoTextScaling(
            child: TextField(
              controller: _textController,
              focusNode: _textFocus,
              readOnly: _textCommitting,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              style: TextBoxModel.style(text.fontSize * s, text.color),
              cursorColor: text.color,
              cursorWidth: cursorWidth,
              decoration: const InputDecoration.collapsed(hintText: null),
            ),
          ),
        ),
      ),
    );
  }

  void _drawCurve(LineTool tool, Color color, double width, Offset pos) {
    final grid = tool.gridSize;
    final p = tool.snapToGrid ? Offset((pos.dx / grid).roundToDouble() * grid, (pos.dy / grid).roundToDouble() * grid) : pos;
    final curve = _curve;
    if (curve == null) {
      _curveInitial = p;
      _curve = LineCurve.start(tool, p, color, width);
      _curveToolID = tool.toolID;
      _curveStrokeID = IdGenerator.next();
    } else {
      final start = tool.lineOrigin == LineOrigin.center ? _curveInitial * 2 - p : _curveInitial;
      _curve = curve.copyWith(start: start, end: p);
    }
    activeStrokes = [_curve!.toStroke(strokeID: _curveStrokeID)];
  }

  /// Pointers that act on an open curve: the stylus, and fingers if the tool draws with them
  /// (other touches pan and zoom).
  bool _takesCurveTouch(PointerEvent event, Tool tool) =>
      event.kind == PointerDeviceKind.stylus || event.kind == PointerDeviceKind.invertedStylus ||
      (tool.finger && event.kind == PointerDeviceKind.touch);

  /// A touch on an open curve: grabs a handle or the curve, or commits it (touch next to it).
  void _curvePointerDown(PointerEvent event) {
    final curve = _curve!;
    final canvasBox = _canvasKey.currentContext!.findRenderObject() as RenderBox;
    final pos = canvasBox.globalToLocal(event.position);
    final handle = curve.hit(pos, _curveHitRadius);
    if (handle != null) {
      _curveDrag = handle;
      _curveDragPointer = event.pointer;
      _curveDragFrom = pos;
      _curveBeforeDrag = curve;
    } else {
      _swallowedPointer = event.pointer;
      _commitCurve();
    }
  }

  /// Commits the curve as a plain shape stroke (one undo step) and remembers its amplitude,
  /// period and spacing in its tool.
  void _commitCurve() {
    final curve = _curve;
    if (curve == null) return;
    final stroke = curve.toStroke(strokeID: _curveStrokeID);
    _curve = null;
    _curveOpen = false;
    _curveDrag = null;
    _curveDragPointer = null;
    activeStrokes = [];

    final tools = ref.read(editorSetupProvider)[editorIndex].tools;
    final index = tools.indexWhere((t) => t.toolID == _curveToolID);
    final tool = index < 0 ? null : tools[index];
    if (tool is LineTool) ref.read(editorSetupProvider.notifier).setTool(editorIndex, index, curve.rememberIn(tool));

    pendingStrokes = [...pendingStrokes, stroke];
    unawaited(ref.read(documentProvider(docID).notifier).modifyElements(pageID, [stroke], [], [], []).whenComplete(() {
      if (!mounted) return;
      setState(() => pendingStrokes = [for (final s in pendingStrokes) if (!identical(s, stroke)) s]);
    }));
    if (mounted) setState(() {});
  }

  void addLinePointsToActiveStroke(LineTool tool, Color color, PointModel point) {
    final grid = tool.gridSize;



    if(activeStrokes.isEmpty) {
      activeStrokes = [];
      initialPosition = point.pos;
      activeStrokes.add(Stroke(color: color, width: -1, points: [point], kind: StrokeKind.shape));       //straight segments, sharp corners

      if(tool.line == LineType.line) activeStrokes.last.points.addAll([point, point]);
      if(tool.line == LineType.arrow) activeStrokes.last.points.addAll([point, point, point, point, point]);

    }
    else if ((point.pos-activeStrokes.last.points.last.pos).distance > activeStrokes.last.points.last.width*0.1 && tool.lineOrigin == LineOrigin.corner){               //only add new point when the gap exceeds a minimum distance
      if(tool.line == LineType.line) {
        activeStrokes.last.points.last = point;
      } else if(tool.line == LineType.arrow) {
        if (tool.snapToGrid) {
          activeStrokes.last.points[0] = activeStrokes.last.points[0].copyWith(pos: Offset((initialPosition.dx/grid).roundToDouble()*grid, (initialPosition.dy/grid).roundToDouble()*grid));
          activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: Offset((initialPosition.dx/grid).roundToDouble()*grid, (initialPosition.dy/grid).roundToDouble()*grid));
          point = point.copyWith(pos: Offset((point.pos.dx/grid).roundToDouble()*grid, (point.pos.dy/grid).roundToDouble()*grid));
        }
        activeStrokes.last.points[2] = point;
        activeStrokes.last.points[4] = point;


        final dir = activeStrokes.last.points[2].pos - activeStrokes.last.points[0].pos;
        double length = dir.distance;
        if (length == 0.0) length = 0.1;
        final unit = Offset(dir.dx / length, dir.dy / length);
        final normal = Offset(-unit.dy, unit.dx);
        double arrowLength = 5*point.width;
        double arrowWidth = 5*point.width;
        final base = activeStrokes.last.points[2].pos - unit * arrowLength;
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: base + normal * arrowWidth);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: base - normal * arrowWidth);
      }

    }
    else if((point.pos-activeStrokes.last.points.last.pos).distance > activeStrokes.last.points.last.width*0.1 && tool.lineOrigin == LineOrigin.center) {
      if (tool.line == LineType.line) {
        activeStrokes.last.points.last = point;
        activeStrokes.last.points.first = PointModel(
            pos: point.pos - (point.pos - activeStrokes.last.points[1].pos) * 2,
            width: point.width);
      }
      else if (tool.line == LineType.arrow) {
        if (tool.snapToGrid) {
          activeStrokes.last.points[1] = activeStrokes.last.points[1].copyWith(pos: Offset((initialPosition.dx/grid).roundToDouble()*grid, (initialPosition.dy/grid).roundToDouble()*grid));
          point = point.copyWith(pos: Offset((point.pos.dx/grid).roundToDouble()*grid, (point.pos.dy/grid).roundToDouble()*grid));
        }
        activeStrokes.last.points[2] = point;
        activeStrokes.last.points[4] = point;
        final dir = activeStrokes.last.points[2].pos - activeStrokes.last.points[0].pos;
        double length = dir.distance;
        if (length == 0.0) length = 0.1;
        final unit = Offset(dir.dx / length, dir.dy / length);
        final normal = Offset(-unit.dy, unit.dx);
        double arrowLength = 5 * point.width;
        double arrowWidth = 5 * point.width;
        final base = activeStrokes.last.points[2].pos - unit * arrowLength;
        activeStrokes.last.points[5] = activeStrokes.last.points[5].copyWith(pos: base + normal * arrowWidth);
        activeStrokes.last.points[3] = activeStrokes.last.points[3].copyWith(pos: base - normal * arrowWidth);
        activeStrokes.last.points.first = PointModel(pos: point.pos - (point.pos - activeStrokes.last.points[1].pos) * 2, width: point.width);
      }
    }



    if (tool.snapToGrid) {

      if (tool.line==LineType.line) {
        for (int i = 0; i<activeStrokes.last.points.length;i++) {
          activeStrokes.last.points[i] = activeStrokes.last.points[i].copyWith(pos: Offset((activeStrokes.last.points[i].pos.dx/grid).roundToDouble()*grid, (activeStrokes.last.points[i].pos.dy/grid).roundToDouble()*grid));
        }
      }
    }



  }



  bool circleIntersectsRect(Offset center, double radius, Rect rect) {
    double closestX = center.dx.clamp(rect.left, rect.right);
    double closestY = center.dy.clamp(rect.top, rect.bottom);

    double dx = center.dx - closestX;
    double dy = center.dy - closestY;

    return (dx * dx + dy * dy) <= radius * radius;
  }


  /// Bounding boxes for the eraser's early rejection, per stroke object (FX-01: computing them
  /// walked every point of every page stroke on each eraser event). Page strokes don't change
  /// their points; a changed stroke is a new object. Empty strokes are never asked for.
  static final Expando<Rect> _eraserBoundsCache = Expando();

  static Rect _eraserBounds(Stroke stroke) => _eraserBoundsCache[stroke] ??= () {
    double minX = stroke.points.first.pos.dx;
    double maxX = stroke.points.first.pos.dx;
    double minY = stroke.points.first.pos.dy;
    double maxY = stroke.points.first.pos.dy;
    for (final pt in stroke.points) {
      minX = min(minX, pt.pos.dx - pt.width / 2);
      maxX = max(maxX, pt.pos.dx + pt.width / 2);
      minY = min(minY, pt.pos.dy - pt.width / 2);
      maxY = max(maxY, pt.pos.dy + pt.width / 2);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }();

  /// Partial eraser: cuts the page strokes and the pieces cut earlier in this drag at each eraser
  /// position in [steps]. Cut page strokes go to [erasedStrokes] (hidden), their pieces to
  /// [_erasePieces].
  void _partialErase(List<Stroke> pageStrokes, List<Offset> steps, Set<int> alreadyErased) {
    bool near(Stroke stroke, Offset center) =>
        _eraserBounds(stroke).inflate(eraseRadius).contains(center);

    for (final center in steps) {
      final cutAgain = <({Stroke stroke, int originID})>[];
      for (final piece in _erasePieces) {
        final pieces = near(piece.stroke, center) ? cutStroke(piece.stroke, center, eraseRadius) : null;
        if (pieces == null) {
          cutAgain.add(piece);
        } else {
          cutAgain.addAll([for (final p in pieces) (stroke: p, originID: piece.originID)]);
        }
      }
      _erasePieces = cutAgain;

      for (final stroke in pageStrokes) {
        if (alreadyErased.contains(stroke.strokeID) || stroke.points.isEmpty || !near(stroke, center)) continue;
        final pieces = cutStroke(stroke, center, eraseRadius);
        if (pieces == null) continue;
        alreadyErased.add(stroke.strokeID);
        erasedStrokes.add(stroke);
        _erasePieces.addAll([for (final p in pieces) (stroke: p, originID: stroke.strokeID)]);
      }
    }
  }

  /// The partial eraser's pieces in page order, with their positions in the stroke list after
  /// the cut strokes ([removedIDs]) are replaced by them, so each piece keeps its stroke's place.
  (List<Stroke>, List<int>) _placePieces(Set<int> removedIDs) {
    final byOrigin = <int, List<Stroke>>{};
    for (final piece in _erasePieces) {
      (byOrigin[piece.originID] ??= []).add(piece.stroke);
    }
    final page = ref.read(documentProvider(docID)).loadedPage(pageID);
    final pieces = <Stroke>[];
    final indexes = <int>[];
    var position = 0;
    for (final stroke in page?.strokes ?? const <Stroke>[]) {
      if (!removedIDs.contains(stroke.strokeID)) {
        position++;
        continue;
      }
      for (final piece in byOrigin[stroke.strokeID] ?? const <Stroke>[]) {
        pieces.add(piece);
        indexes.add(position++);
      }
    }
    return (pieces, indexes);
  }

  bool strokeHitByEraser(Stroke stroke, Offset eraserPos, double eraseRadius) {
    if (stroke.points.isEmpty) return false;

    //bounding box check for early abort check
    final bounds = _eraserBounds(stroke);
    if (eraserPos.dx < bounds.left - eraseRadius ||
        eraserPos.dx > bounds.right + eraseRadius ||
        eraserPos.dy < bounds.top - eraseRadius ||
        eraserPos.dy > bounds.bottom + eraseRadius) {
      return false; // eraser far away --> abort immediately
    }

    //stroke is  only one point
    if (stroke.points.length == 1) {
      final pt = stroke.points.first;
      final radius = eraseRadius + pt.width / 2;
      return (pt.pos - eraserPos).distance < radius;
    }

    // checks segments for strokes with 2+ points
    for (int i = 0; i < stroke.points.length - 1; i++) {
      final a = stroke.points[i].pos;
      final b = stroke.points[i + 1].pos;
      final radius = eraseRadius + max(stroke.points[i].width, stroke.points[i + 1].width)/2;

      if (distanceToSegment(eraserPos, a, b) < radius) {
        return true;
      }
    }

    return false;
  }

  double distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final ap = p - a;
    final abLengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;

    if (abLengthSquared == 0) return (p - a).distance; // a == b

    final t = (ap.dx * ab.dx + ap.dy * ab.dy) / abLengthSquared;
    if (t < 0) return (p - a).distance;
    if (t > 1) return (p - b).distance;

    final projection = Offset(a.dx + t * ab.dx, a.dy + t * ab.dy);
    return (p - projection).distance;
  }



  List<Offset> getRotatedRectCorners(Offset topLeft, double width, double height, double rotation) {
    final center = topLeft + Offset(width/2, height/2);

    List<Offset> corners = [
      topLeft,
      topLeft + Offset(width, 0),
      topLeft + Offset(width, height),
      topLeft + Offset(0, height),
    ];

    return corners.map((corner) {
      final vec = corner - center;
      final rotated = Offset(
        vec.dx * cos(rotation) - vec.dy * sin(rotation),
        vec.dx * sin(rotation) + vec.dy * cos(rotation),
      );
      return center + rotated;
    }).toList();
  }

  bool circleIntersectsPolygonEdge(Offset center, double radius, List<Offset> polygon) {
    for (int i = 0; i < polygon.length; i++) {
      final a = polygon[i];
      final b = polygon[(i + 1) % polygon.length];

      if (distanceToSegment(center, a, b) <= radius) {
        return true;
      }
    }
    return false;
  }

}