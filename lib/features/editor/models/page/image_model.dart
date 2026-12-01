import 'package:archive/archive.dart';
import 'package:flutter/widgets.dart';
import 'package:frognotes/core/utils/id_generator.dart';
import 'dart:typed_data';


/// The file bytes (PNG, JPEG, ...) of an image and their content ID, shared by all copies of an
/// [ImageModel] (they all show the same picture). The ID is computed at most once.
class _ImageContent {
  _ImageContent(this.bytes, [this._id]);

  final Uint8List bytes;
  int? _id;

  int get id => _id ??= ImageModel.contentID(bytes);
}

/// An image placed on a page. Immutable (D1): changes produce a new model via [copyWith].
///
/// Holds only the encoded file bytes, not the decoded picture: decoded pictures take a lot of
/// (GPU) memory and are managed by `DecodedImages`, which frees them when no loaded page needs
/// them any more.
class ImageModel {
  final double width;
  final double height;
  final Offset position;
  final double rotation;
  final int imageID;
  final _ImageContent _content;

  /// [encodedBytes]: the image file's bytes (PNG, JPEG, ...). They are stored as they are, so the
  /// image is never re-encoded on save.
  ImageModel({
    required this.height,
    required this.width,
    required this.position,
    required this.rotation,
    required Uint8List encodedBytes,
    int? imageID,
  }) : imageID = imageID ?? IdGenerator.next(), _content = _ImageContent(encodedBytes);

  ImageModel._shared({
    required this.height,
    required this.width,
    required this.position,
    required this.rotation,
    required this.imageID,
    required _ImageContent content,
  }) : _content = content;

  ImageModel copyWith({
    double? height,
    double? width,
    Offset? position,
    double? rotation,
    int? imageID
  }) {
    return ImageModel._shared(
      height: height ?? this.height,
      width: width ?? this.width,
      position: position ?? this.position,
      rotation: rotation ?? this.rotation,
      imageID: imageID ?? this.imageID,
      content: _content,
    );
  }

  Rect getBounds() {
    return Rect.fromLTRB(position.dx, position.dy, position.dx+width, position.dy+height);
  }

  ImageModel copy() {
    return ImageModel._shared(
      position: position,
      height: height,
      width: width,
      rotation: rotation,
      imageID: IdGenerator.next(),
      content: _content,
    );
  }

  /// The image file's bytes.
  Uint8List get bytes => _content.bytes;

  /// Identifies the picture (not the placement): equal for all images showing the same bytes
  /// ([contentID] of [bytes]). Also the ID of its image block in a `.bnf` file.
  int get pictureID => _content.id;

  Map<String, dynamic> toJson() {
    return {
      'dx': position.dx,
      'dy': position.dy,
      'rotation': rotation,
      'width': width,
      'height': height,
      'imageID': imageID,
    };
  }

  /// The image file's bytes (kept for callers that encode pages).
  Future<Uint8List> encodedBytes() async => bytes;

  /// ID of the image block holding [encoded] in a `.bnf` file: a 53-bit FNV-1a hash of the content,
  /// so the same picture is stored only once per file. (53 bits: exact integers on the web too.)
  static int contentID(Uint8List encoded) {
    // FNV-1a, 64 bit (wrapping multiplication on the native int).
    var hash = 0xcbf29ce484222325;
    for (final byte in encoded) {
      hash ^= byte;
      hash *= 0x100000001b3;
    }
    return hash & 0x1FFFFFFFFFFFFF;
  }

  /// Encodes the placement of this image plus a reference to its image block.
  /// Returns the bytes for the page record and the image block (ID + encoded image) to store with it.
  Future<({Uint8List bytes, int blockID, Uint8List image})> encode() async {
    final encoded = bytes;
    final blockID = pictureID;
    final data = ByteData(56)
      ..setFloat64(0, width, Endian.little)
      ..setFloat64(8, height, Endian.little)
      ..setFloat64(16, position.dx, Endian.little)
      ..setFloat64(24, position.dy, Endian.little)
      ..setFloat64(32, rotation, Endian.little)
      ..setUint64(40, imageID, Endian.little)
      ..setUint64(48, blockID, Endian.little);
    return (bytes: data.buffer.asUint8List(), blockID: blockID, image: encoded);
  }

  /// Length of the bytes produced by [encode].
  static const int encodedLength = 56;

  /// Decodes bytes produced by [encode]. [readImage] returns the content of an image block.
  static Future<ImageModel> decode(Uint8List bytes, Future<Uint8List?> Function(int blockID) readImage) async {
    final data = ByteData.sublistView(bytes);
    final blockID = data.getUint64(48, Endian.little);
    final encoded = await readImage(blockID);
    if (encoded == null) {
      throw Exception('Image block $blockID is missing');
    }
    return ImageModel._shared(
      width: data.getFloat64(0, Endian.little),
      height: data.getFloat64(8, Endian.little),
      position: Offset(data.getFloat64(16, Endian.little), data.getFloat64(24, Endian.little)),
      rotation: data.getFloat64(32, Endian.little),
      imageID: data.getUint64(40, Endian.little),
      content: _ImageContent(encoded, blockID),
    );
  }



  static Future<ImageModel?> fromJson(Map<String, dynamic> json, List<ArchiveFile> archivedImages) async {


    final imageID = json['imageID'];


    final fileName = "$imageID.png";

    ArchiveFile? png;

    try {
      png = archivedImages.firstWhere((f) => f.name == fileName);
    } catch (_) {
      print("Couldnt find png image file in archive");
      return null;
    }

    final bytes = png.content;

    return ImageModel(
      width: json['width']?.toDouble() ?? 0.0,
      height: json['height']?.toDouble() ?? 0.0,
      position: Offset(
        json['dx']?.toDouble() ?? 0.0,
        json['dy']?.toDouble() ?? 0.0,
      ),
      rotation: json['rotation']?.toDouble() ?? 0.0,
      encodedBytes: bytes,
      imageID: imageID,
    );
  }




}