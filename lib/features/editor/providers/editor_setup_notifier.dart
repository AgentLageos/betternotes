import 'dart:convert';
import 'dart:io';

import 'package:frognotes/features/editor/models/page/page_model.dart';
import 'package:frognotes/features/editor/models/tools/eraser_tool.dart';
import 'package:frognotes/features/editor/models/tools/laser_tool.dart';
import 'package:frognotes/features/editor/models/tools/text_tool.dart';
import 'package:frognotes/features/editor/models/tools/pen_tool.dart';
import 'package:frognotes/features/editor/models/tools/selection_tool.dart';
import 'package:frognotes/features/editor/models/tools/tool.dart';
import 'package:frognotes/features/editor/models/page/editor_setup.dart';
import 'package:frognotes/features/editor/models/page/toolbar_layout.dart';
import 'package:frognotes/features/editor/models/page/page_preset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/global_providers.dart';
import '../models/tools/line_tool.dart';
import '../models/tools/shape_tool.dart';
import 'package:path/path.dart' as p;


class EditorSetupNotifier extends Notifier<List<EditorSetup>> {

  int currentEditorID = 0;


  late final dir = ref.read(platformProvider).homeDirectory;
  late File file = File(p.join(dir, 'config', 'editor_setup.json'));

  bool loaded = false;


  @override
  List<EditorSetup> build() {
    _init();
    return [EditorSetup()];
  }

  Future<void> _init() async {
    if (loaded) return;
    loaded = true;
    await loadSettings();
  }







  /// The tool selected before the current one, per editor (not saved): where the eraser and the
  /// selection tool return to ([returnToPreviousTool]).
  final Map<int, int> _previousToolIndex = {};

  /// Selects the tool that was selected before the current one, if there is one.
  Future<void> returnToPreviousTool(int editorIndex) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;
    final previous = _previousToolIndex[editorIndex];
    final setup = state[editorIndex];
    if (previous == null || previous >= setup.tools.length || previous == setup.toolIndex) return;
    await setToolIndex(editorIndex, previous);
  }

  Future<void> setToolIndex(int editorIndex, int toolIndex) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;
    final current = state[editorIndex].toolIndex;
    if (current != toolIndex) _previousToolIndex[editorIndex] = current;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedTool', toolIndex);

    final newSetups = [...state];

    newSetups[editorIndex] = newSetups[editorIndex].copyWith(toolIndex: toolIndex);

    state = newSetups;
  }

  Future<void> setEraserWidth(int editorIndex, double width) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('eraseWidth', width);


    final newSetups = [...state];

    newSetups[editorIndex] = newSetups[editorIndex].copyWith(eraserWidth: width);

    state = newSetups;
  }


  double getEraserWidth(int editorIndex) {
    final setups = [...state];
    final eraserWidth = setups[editorIndex].widths[setups[editorIndex].widthIndex];
    return eraserWidth;

  }


  Future<void> setColorIndex(int editorIndex, int index) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedColorIndex', index);

    final newSetups = [...state];

    newSetups[editorIndex] = newSetups[editorIndex].copyWith(colorIndex: index);

    state = newSetups;
  }

  Future<void> setWidthIndex(int editorIndex, int index) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectedWidthIndex', index);

    final newSetups = [...state];

    newSetups[editorIndex] = newSetups[editorIndex].copyWith(widthIndex: index);

    state = newSetups;
  }

  Future<void> setSelectionShape(int editorIndex, int shape) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('selectionShape', shape);

    final newSetups = [...state];

    newSetups[editorIndex] = newSetups[editorIndex].copyWith(selectionShape: shape);

    state = newSetups;
  }

  Future<void> setSelectionMode(int editorIndex, bool mode) async {
    if (editorIndex < 0 || editorIndex >= state.length) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('selectionMode', mode);
    final newSetups = [...state];
    newSetups[editorIndex] = newSetups[editorIndex].copyWith(selectionMode: mode);
    state = newSetups;
  }




  /// Applies a change to one editor setup (see [ToolbarLayout] for the toolbar
  /// operations), replaces the state and saves it. With [save] false the change is
  /// only shown (e.g. while a section border is dragged); save at the end.
  void updateSetup(int editorIndex, EditorSetup Function(EditorSetup setup) change, {bool save = true}) {
    if (editorIndex < 0 || editorIndex >= state.length) return;
    final updated = change(state[editorIndex]);
    if (!identical(updated, state[editorIndex])) {
      final newList = [...state];
      newList[editorIndex] = updated;
      state = newList;
    }
    if (save) saveToJson();
  }

  void setSpaces(int editorIndex, List<double> spaces) =>
      updateSetup(editorIndex, (s) => s.copyWith(spaces: [...spaces]));

  void setTools(int editorIndex, List<Tool> tools) {
    _previousToolIndex.remove(editorIndex);     // indexes of the old tool list
    _setTools(editorIndex, tools);
  }

  void _setTools(int editorIndex, List<Tool> tools) => updateSetup(
      editorIndex, (s) => s.copyWith(tools: [...tools], toolIndex: s.toolIndex.clamp(0, tools.length - 1)));

  void setTool(int editorIndex, int toolIndex, Tool tool) =>
      updateSetup(editorIndex, (s) => s.replaceTool(toolIndex, tool));

  void setWidth(int editorIndex, int index, double width) =>
      updateSetup(editorIndex, (s) => s.replaceWidth(index, width));

  void setColor(int editorIndex, int index, Color color) =>
      updateSetup(editorIndex, (s) => s.replaceColor(index, color));


  /// Makes [preset] the page setup of new documents.
  void applyPresetToDefaultPage(int editorIndex, PagePreset preset) =>
      updateSetup(editorIndex, (s) => s.copyWith(defaultPage: preset.applyTo(s.defaultPage)));

  /// Adds a custom preset, or replaces the one with the same ID.
  void savePagePreset(int editorIndex, PagePreset preset) => updateSetup(editorIndex, (s) {
        final list = [...s.pagePresets];
        final i = list.indexWhere((p) => p.id == preset.id);
        if (i == -1) {
          list.add(preset);
        } else {
          list[i] = preset;
        }
        return s.copyWith(pagePresets: list);
      });

  void deletePagePreset(int editorIndex, String id) =>
      updateSetup(editorIndex, (s) => s.copyWith(pagePresets: s.pagePresets.where((p) => p.id != id).toList()));

  void setDefaultPage({required int editorIndex, Color? pageColor, double? pageWidth, double? pageHeight, double? verticalSpace, double? horizontalSpace, Color? backgroundStrokeColor, double? backgroundStrokeWidth}) {

    PageModel newDefaultPage = state[editorIndex].defaultPage;

    if (pageColor != null) newDefaultPage = newDefaultPage.copyWith(pageColor: pageColor);
    if (pageWidth != null) newDefaultPage = newDefaultPage.copyWith(pageWidth: pageWidth);
    if (pageHeight != null) newDefaultPage = newDefaultPage.copyWith(pageHeight: pageHeight);
    if (verticalSpace != null) newDefaultPage = newDefaultPage.copyWith(verticalSpaces: [verticalSpace]);
    if (horizontalSpace != null) newDefaultPage = newDefaultPage.copyWith(horizontalSpaces: [horizontalSpace]);

    horizontalSpace ??= newDefaultPage.horizontalSpaces.isNotEmpty ? newDefaultPage.horizontalSpaces.first : 0;
    verticalSpace ??= newDefaultPage.verticalSpaces.isNotEmpty ? newDefaultPage.verticalSpaces.first : 0;
    backgroundStrokeColor ??= newDefaultPage.backgroundStrokes.isNotEmpty ? newDefaultPage.backgroundStrokes.first.color : Colors.grey;
    backgroundStrokeWidth ??= newDefaultPage.backgroundStrokes.isNotEmpty ? newDefaultPage.backgroundStrokes.first.width : 0.4;


    newDefaultPage = newDefaultPage.withBackgroundSpacing([horizontalSpace], [verticalSpace], backgroundStrokeColor, backgroundStrokeWidth);


    final newState = [...state];
    newState[editorIndex] = state[editorIndex].copyWith(defaultPage: newDefaultPage);

    state = newState;
    saveToJson();




  }





  Future<Map<String, dynamic>> loadConfig() async {
    await checkIfConfigFileExists();
    final String jsonString = await file.readAsString();
    return json.decode(jsonString);
  }

  Future<void> checkIfConfigFileExists() async {
    if (!await file.exists()) {
      print('toolbar.json nicht gefunden');
      await generateJson();
    }
  }


  Future<void> generateJson() async {

    final preset = [EditorSetup()];

    List<Tool> tools = ToolbarDefaults.tools;

    final jsonData = {
      'setups': preset.map((setup) {
        return {

          'selectorPools': ToolbarDefaults.selectorPools,
          'toolsOld': [0,1,2,3,4,8,8,8],
          'tools': tools.map((tool) => tool.toJson()).toList(),
          'toolIndex': 0,
          'widths': ToolbarDefaults.widths,
          'widthIndex': 0,
          'colors': ToolbarDefaults.colors.map((c) => c.toARGB32()).toList(),
          'colorIndex' : 0,
          'eraserWidth' :4.0,
          'selectionShape' : 0,
          'selectionMode' : false,
          'selectionColor' :  Colors.blue.toARGB32(),
          'spaces' : ToolbarDefaults.spaces,
          'defaultPage' : PageModel(pageHeight: 297, pageWidth: 210, pageColor: Colors.white).toJson(),
        };
      }).toList(),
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




  Future<void>? _saving;
  bool _saveAgain = false;

  /// Writes the setups to the config file. Calls during a running write are
  /// merged into one more write afterwards, so writes never overlap.
  Future<void> saveToJson() async {
    if (_saving != null) {
      _saveAgain = true;
      return _saving;
    }
    _saving = () async {
      do {
        _saveAgain = false;
        await _writeJson();
      } while (_saveAgain);
    }();
    try {
      await _saving;
    } finally {
      _saving = null;
    }
  }

  Future<void> _writeJson() async {

    final jsonData = {
      //'currentDocIndex': currentDocIndex,

      'setups': state.map((setup) {
        return {
          'selectorPools': setup.selectorPools,
          //'toolsOld': setup.toolsOld,
          'tools': setup.tools.map((tool) => tool.toJson()).toList(),
          'toolIndex': setup.toolIndex,
          'widths': setup.widths,
          'widthIndex': setup.widthIndex,
          'colors': setup.colors.map((c) => c.toARGB32()).toList(),
          'colorIndex' : setup.colorIndex,
          'eraserWidth' : setup.eraserWidth,
          'selectionShape' : setup.selectionShape,
          'selectionMode' : setup.selectionMode,
          'selectionColor' :  setup.selectionColor.toARGB32(),
          'spaces' : setup.spaces,
          'defaultPage' : setup.defaultPage.toJson(),
          'pagePresets' : setup.pagePresets.map((p) => p.toJson()).toList(),
          'textToolOffered': true,
        };
      }).toList(),
    };

    await file.writeAsString(
      jsonEncode(jsonData),
      flush: true,
    );
  }





  Future<void> loadSettings() async {
    Map<String, dynamic> json = await loadConfig();

    try {
      await setStateFromJson(json);
    } catch (e, stackTrace) {
      print('Error loading config!: $e');
      print(stackTrace);
      print('Reseting Config...');

      await generateJson();
      await setStateFromJson(json);

    }

  }



  Future<void> setStateFromJson(Map<String, dynamic> json) async {
    final setupsJson = json['setups'] as List;

    final loadedSetups = await Future.wait(
      setupsJson.map((setupJson) async {
        return EditorSetup(
          selectorPools: List<int>.from(setupJson['selectorPools']),
          tools: withTextTool(toolsFromJson(setupJson['tools']), offered: setupJson['textToolOffered'] == true),
          toolIndex: setupJson['toolIndex'],
          widths: List<double>.from(setupJson['widths']),
          widthIndex: setupJson['widthIndex'],
          colors: (setupJson['colors'] as List).map((v) => Color(v)).toList(),
          colorIndex: setupJson['colorIndex'],
          eraserWidth: setupJson['eraserWidth'],
          selectionShape: setupJson['selectionShape'],
          selectionMode: setupJson['selectionMode'],
          selectionColor: Color(setupJson['selectionColor']),
          spaces: (setupJson['spaces'] as List).map((s) => (s as num).toDouble()).toList(),
          defaultPage: await PageModel.fromJson(setupJson['defaultPage']),
          pagePresets: [
            for (final p in (setupJson['pagePresets'] as List? ?? const []))
              PagePreset.fromJson(Map<String, dynamic>.from(p)),
          ],
        );
      }),
    );

    state = loadedSetups;
  }



  /// Toolbars saved before the text tool existed get it once (before the laser, else at the end);
  /// removed afterwards it stays removed ([offered] is saved with the setup).
  static List<Tool> withTextTool(List<Tool> tools, {required bool offered}) {
    if (offered || tools.any((t) => t is TextTool)) return tools;
    final laser = tools.indexWhere((t) => t is LaserTool);
    return [...tools]..insert(laser < 0 ? tools.length : laser, TextTool());
  }

  List<Tool> toolsFromJson(List jsonList) {
    return jsonList.map<Tool>((json) {
      switch (json['type']) {
        case 'PenTool':
          return PenTool.fromJson(json);
        case 'EraserTool':
          return EraserTool.fromJson(json);
        case 'SelectionTool':
          return SelectionTool.fromJson(json);
        case 'LineTool':
          return LineTool.fromJson(json);
        case 'ShapeTool':
          return ShapeTool.fromJson(json);
        case 'LaserTool':
          return LaserTool.fromJson(json);
        case 'TextTool':
          return TextTool.fromJson(json);
        default:
          return PenTool.fromJson(json);
      }
    }).toList();
  }









  List<EditorSetup> copyWith(List<EditorSetup> editors) {
    return editors;
  }


}