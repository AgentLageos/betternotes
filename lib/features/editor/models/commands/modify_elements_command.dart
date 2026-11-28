import '../page/image_model.dart';
import 'command.dart';
import 'package:betternotes/features/editor/models/page/stroke.dart';


class ModifyElementsCommand extends Command {
  final List<Stroke> addedStrokes;
  final List<ImageModel> addedImages;
  final List<Stroke> removedStrokes;
  final List<ImageModel> removedImages;

  /// Where each of [removedStrokes] / [removedImages] was in the page's list before the change
  /// (same order). Undo puts them back there, so overlaps look as before.
  final List<int> removedStrokeIndexes;
  final List<int> removedImageIndexes;
  final int pageID;

  ModifyElementsCommand({
    required this.addedStrokes,
    required this.addedImages,
    required this.removedStrokes,
    required this.removedImages,
    required this.removedStrokeIndexes,
    required this.removedImageIndexes,
    required this.pageID,
    super.commandID,
  });

}