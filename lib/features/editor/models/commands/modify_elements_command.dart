import '../page/image_model.dart';
import '../page/text_box_model.dart';
import 'command.dart';
import 'package:frognotes/features/editor/models/page/stroke.dart';


class ModifyElementsCommand extends Command {
  final List<Stroke> addedStrokes;
  final List<ImageModel> addedImages;
  final List<Stroke> removedStrokes;
  final List<ImageModel> removedImages;

  /// Where each of [removedStrokes] / [removedImages] was in the page's list before the change
  /// (same order). Undo puts them back there, so overlaps look as before.
  final List<int> removedStrokeIndexes;
  final List<int> removedImageIndexes;

  /// Text boxes, like the images.
  final List<TextBoxModel> addedTexts;
  final List<TextBoxModel> removedTexts;
  final List<int> removedTextIndexes;

  /// Where [addedStrokes] go in the page's stroke list after the change (same order), or null to
  /// append them (drawn on top). Set by the partial eraser, so pieces keep their stroke's place.
  final List<int>? addedStrokeIndexes;
  final int pageID;

  ModifyElementsCommand({
    required this.addedStrokes,
    required this.addedImages,
    required this.removedStrokes,
    required this.removedImages,
    required this.removedStrokeIndexes,
    required this.removedImageIndexes,
    this.addedStrokeIndexes,
    this.addedTexts = const [],
    this.removedTexts = const [],
    this.removedTextIndexes = const [],
    required this.pageID,
    super.commandID,
  });

}