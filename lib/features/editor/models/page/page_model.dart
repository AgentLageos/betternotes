import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:frognotes/features/editor/models/page/point.dart';
import 'package:flutter/material.dart';
import 'image_model.dart';
import 'text_box_model.dart';
import 'stroke.dart';
import 'package:frognotes/core/utils/id_generator.dart';




/// A page of an embedded PDF shown as a page's background (M6, D8): the `.bnf` block holding the
/// PDF and the page in it (0-based). The PDF draws itself at the page's size (its own aspect).
@immutable
class PdfBackground {
  const PdfBackground({required this.blockID, required this.pageIndex});

  final int blockID;
  final int pageIndex;

  @override
  bool operator ==(Object other) => other is PdfBackground && other.blockID == blockID && other.pageIndex == pageIndex;

  @override
  int get hashCode => Object.hash(blockID, pageIndex);
}

/// A page decoded without its images ([PageModel.decodeWithoutImages]): the page and the encoded
/// records of its images and background image.
typedef DecodedPage = ({PageModel page, List<Uint8List> images, Uint8List? backgroundImage});

/// One page. Immutable (D1): all fields are final, lists are unmodifiable, changes go through
/// [copyWith]. Render state (the tile grid) lives in `pageTilesProvider`, not here.
class PageModel {
  final List<Stroke> strokes;
  final List<Stroke> backgroundStrokes;
  final List<ImageModel> images;
  /// Text boxes, drawn above the images and markers and under the ink.
  final List<TextBoxModel> texts;
  final double pageHeight;
  final double pageWidth;
  final Color pageColor;
  final int pageID;

  final List<double> verticalSpaces;
  final List<double> horizontalSpaces;

  final ImageModel? backgroundImage;

  /// A PDF page under everything else on the page (imported PDFs). A page has either this or
  /// [backgroundImage].
  final PdfBackground? pdfBackground;

  /// Placeholder for a page that is not loaded (outside the lazy-loading window).
  final bool isTemp;

  /// Strokes are stored [Stroke.frozen], so nothing can change them after they enter a page.
  PageModel({
    List<double>? verticalSpaces,
    List<double>? horizontalSpaces,
    List<Stroke>? strokes,
    List<Stroke>? backgroundStrokes,
    List<ImageModel>? images,
    List<TextBoxModel>? texts,
    double? pageHeight,
    double? pageWidth,
    Color? pageColor,
    bool? isTemp,
    int? pageID,
    this.backgroundImage,
    this.pdfBackground,
  }) :  pageID = pageID ?? IdGenerator.next(),
        strokes = List.unmodifiable([for (final s in strokes ?? const <Stroke>[]) s.frozen()]),
        backgroundStrokes = List.unmodifiable([for (final s in backgroundStrokes ?? const <Stroke>[]) s.frozen()]),
        images = List.unmodifiable(images ?? const <ImageModel>[]),
        texts = List.unmodifiable(texts ?? const <TextBoxModel>[]),
        pageHeight = pageHeight ?? 297,
        pageWidth = pageWidth ?? 210,
        pageColor = pageColor ?? Colors.white,
        verticalSpaces = List.unmodifiable(verticalSpaces ?? const <double>[]),
        horizontalSpaces = List.unmodifiable(horizontalSpaces ?? const <double>[]),
        isTemp = isTemp ?? false;

  PageModel copyWith({
    List<Stroke>? strokes,
    List<Stroke>? backgroundStrokes,
    List<ImageModel>? images,
    List<TextBoxModel>? texts,
    double? pageHeight,
    double? pageWidth,
    Color? pageColor,
    int? pageID,
    List<double>? verticalSpaces,
    List<double>? horizontalSpaces,
    bool? isTemp,
    ImageModel? backgroundImage,
    PdfBackground? pdfBackground,
  }) {
    return PageModel(
      strokes: strokes ?? this.strokes,
      backgroundStrokes: backgroundStrokes ?? this.backgroundStrokes,
      images: images ?? this.images,
      texts: texts ?? this.texts,
      pageHeight: pageHeight ?? this.pageHeight,
      pageWidth: pageWidth ?? this.pageWidth,
      pageColor: pageColor?? this.pageColor,
      pageID : pageID ?? this.pageID,
      verticalSpaces: verticalSpaces ?? this.verticalSpaces,
      horizontalSpaces: horizontalSpaces ?? this.horizontalSpaces,
      isTemp: isTemp ?? this.isTemp,
      backgroundImage: backgroundImage ?? this.backgroundImage,
      pdfBackground: pdfBackground ?? this.pdfBackground,
    );
  }

  /// Background line strokes for the given spacings (vertical lines every [verticalSpaces] mm,
  /// horizontal lines every [horizontalSpaces] mm, each list repeated across the page).
  List<Stroke> backgroundStrokesBySpacing(List<double> horizontalSpaces, List<double> verticalSpaces, Color strokeColor, double strokeWidth) {
    final result = <Stroke>[];
    double i = 0;

    if (verticalSpaces.isNotEmpty && verticalSpaces.first>0.1) {
      while (i < pageWidth) {
        for (int j = 0; j < verticalSpaces.length; j++) {
          i += verticalSpaces[j];
          result.add(Stroke(color: strokeColor, width: strokeWidth, points: [PointModel(pos: Offset(i, 0), width: strokeWidth), PointModel(pos: Offset(i, pageHeight), width: strokeWidth)], kind: StrokeKind.shape).frozen());
        }
      }
    }

    if (horizontalSpaces.isNotEmpty && horizontalSpaces.first>0.1) {
      i = 0;
      while (i<pageHeight){
        for (int j = 0; j<horizontalSpaces.length; j++){
          i+=horizontalSpaces[j];
          result.add(Stroke(color: strokeColor, width: strokeWidth, points: [PointModel(pos: Offset(0, i), width: strokeWidth), PointModel(pos: Offset(pageWidth, i), width: strokeWidth)], kind: StrokeKind.shape).frozen());
        }
      }
    }
    return result;
  }

  /// This page with background lines for the given spacings (see [backgroundStrokesBySpacing]).
  PageModel withBackgroundSpacing(List<double> horizontalSpaces, List<double> verticalSpaces, Color strokeColor, double strokeWidth) =>
      copyWith(backgroundStrokes: backgroundStrokesBySpacing(horizontalSpaces, verticalSpaces, strokeColor, strokeWidth));






  Map<String, dynamic> toJson() {
    return {
      //'pageID': pageID,
      'pageWidth': pageWidth,
      'pageHeight': pageHeight,
      'pageColor': pageColor.toARGB32(),
      'verticalSpaces': verticalSpaces,
      'horizontalSpaces': horizontalSpaces,

      'strokes': strokes.map((s) => s.toJson()).toList(),
      'backgroundStrokes': backgroundStrokes.map((s) => s.toJson()).toList(),
      'images': images.map((i) => i.toJson()).toList(),

      //'tiles': tiles.map((row) => row.map((tile) => tile.toJson()).toList()).toList(),
    };
  }

  static Future<PageModel> fromJson(Map<String, dynamic> json, {List<ArchiveFile>? archivedImages, int? pageID}) async {

    List<ImageModel> images = [];

    if(archivedImages != null) {

      if (archivedImages.isNotEmpty){
        images = (await Future.wait(
          (json['images'] as List).map(
                (img) async {
              final result = await ImageModel.fromJson(
                Map<String, dynamic>.from(img),
                archivedImages,
              );
              return result;
            },
          ),
        )).whereType<ImageModel>().toList();


      }
    }



    final strokes = (json['strokes'] as List<dynamic>?)?.map((s) => Stroke.fromJson(Map<String, dynamic>.from(s))).toList() ?? [];

    final backgroundStrokes = (json['backgroundStrokes'] as List<dynamic>?)?.map((s) => Stroke.fromJson(Map<String, dynamic>.from(s))).toList() ?? [];

    final verticalSpaces = (json['verticalSpaces'] as List<dynamic>?)?.where((e) => e != null).map((e) => (e as num).toDouble()).toList() ?? [];

    final horizontalSpaces = (json['horizontalSpaces'] as List<dynamic>?)?.where((e) => e != null).map((e) => (e as num).toDouble()).toList() ?? [];


    final page = PageModel(
      strokes: strokes,
      backgroundStrokes: backgroundStrokes,
      images: images,
      pageWidth: json['pageWidth']?.toDouble() ?? 210,
      pageHeight: json['pageHeight']?.toDouble() ?? 297,
      pageColor: Color(json['pageColor'] ?? 4294967295),
      verticalSpaces: verticalSpaces,
      horizontalSpaces: horizontalSpaces,
      pageID: pageID ?? IdGenerator.next(),
    );

    return page;
  }


  /// Encodes the page for a `.bnf` page record.
  /// Returns the record bytes, the image blocks (block ID -> encoded image) the page references and
  /// the PDF block of its [pdfBackground], if any.
  Future<({Uint8List bytes, Map<int, Uint8List> images, int? pdfBlockID})> encode() async {
    final builder = BytesBuilder();
    final pageIdData = ByteData(8)..setUint64(0, pageID, Endian.little);
    builder.add(pageIdData.buffer.asUint8List());
    final pageWidthData = ByteData(8)..setFloat64(0, pageWidth, Endian.little);
    builder.add(pageWidthData.buffer.asUint8List());
    final pageHeightData = ByteData(8)..setFloat64(0, pageHeight, Endian.little);
    builder.add(pageHeightData.buffer.asUint8List());
    final pageColorData = ByteData(4)..setUint32(0, pageColor.toARGB32(), Endian.little);
    builder.add(pageColorData.buffer.asUint8List());
    final verticalCount = ByteData(4)..setUint32(0, verticalSpaces.length, Endian.little);
    builder.add(verticalCount.buffer.asUint8List());
    for (final space in verticalSpaces) {
      final data = ByteData(8)..setFloat64(0, space, Endian.little);
      builder.add(data.buffer.asUint8List());
    }
    final horizontalCount = ByteData(4)..setUint32(0, horizontalSpaces.length, Endian.little);
    builder.add(horizontalCount.buffer.asUint8List());
    for (final space in horizontalSpaces) {
      final data = ByteData(8)..setFloat64(0, space, Endian.little);
      builder.add(data.buffer.asUint8List());
    }
    final strokeCount = ByteData(4)..setUint32(0, strokes.length, Endian.little);
    builder.add(strokeCount.buffer.asUint8List());
    for (final stroke in strokes) {
      final strokeBytes = stroke.toBytes();

      // length of the stroke block
      final length = ByteData(8)
        ..setUint64(0, strokeBytes.length, Endian.little);

      builder.add(length.buffer.asUint8List());

      // Stroke-Daten
      builder.add(strokeBytes);
    }

    final backgroundStrokeCount = ByteData(4)..setUint32(0, backgroundStrokes.length, Endian.little,);

    builder.add(backgroundStrokeCount.buffer.asUint8List(),);

    for (final stroke in backgroundStrokes) {
      final strokeBytes = stroke.toBytes();
      final length = ByteData(8)..setUint64(0, strokeBytes.length, Endian.little);
      builder.add(length.buffer.asUint8List());
      builder.add(strokeBytes);
    }
    // Images are stored as separate image blocks; the page only holds placement + block ID.
    final imageBlocks = <int, Uint8List>{};
    final imageCount = ByteData(4)..setUint32(0, images.length, Endian.little);
    builder.add(imageCount.buffer.asUint8List());
    for (final image in images) {
      final encoded = await image.encode();
      builder.add(encoded.bytes);
      imageBlocks[encoded.blockID] = encoded.image;
    }
    // Background: 0 none, 1 image placement, 2 PDF page (u64 block ID, u32 page index).
    final backgroundImage = this.backgroundImage;
    final pdfBackground = this.pdfBackground;
    if (pdfBackground != null) {
      builder.addByte(2);
      builder.add((ByteData(12)
            ..setUint64(0, pdfBackground.blockID, Endian.little)
            ..setUint32(8, pdfBackground.pageIndex, Endian.little))
          .buffer
          .asUint8List());
    } else if (backgroundImage != null) {
      builder.addByte(1);
      final encoded = await backgroundImage.encode();
      builder.add(encoded.bytes);
      imageBlocks[encoded.blockID] = encoded.image;
    } else {
      builder.addByte(0);
    }
    // Text boxes: u32 count, then each box (TextBoxModel.encode).
    builder.add((ByteData(4)..setUint32(0, texts.length, Endian.little)).buffer.asUint8List());
    for (final text in texts) {
      builder.add(text.encode());
    }
    return (bytes: builder.takeBytes(), images: imageBlocks, pdfBlockID: pdfBackground?.blockID);
  }







  /// Decodes bytes produced by [encode]. [readImage] returns the content of an image block.
  static Future<PageModel> decode(Uint8List bytes, Future<Uint8List?> Function(int blockID) readImage) =>
      withImages(decodeWithoutImages(bytes), readImage);

  /// Decodes bytes produced by [encode] except the images, which need the UI isolate
  /// (`instantiateImageCodec`). Plain Dart, so it can run in a background isolate (R9-07). The
  /// page comes without images; their encoded records are returned for [withImages]. The strokes'
  /// [Stroke.meshPoints] are built here too, so the renderer doesn't build them on the UI thread.
  static DecodedPage decodeWithoutImages(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);

    int offset = 0;

    final pageID = data.getUint64(offset, Endian.little,);
    offset += 8;
    final pageWidth = data.getFloat64(offset, Endian.little,);
    offset += 8;
    final pageHeight = data.getFloat64(offset, Endian.little,);
    offset += 8;

    final colorValue = data.getUint32(offset, Endian.little,);

    offset += 4;

    final pageColor = Color(colorValue);


    final verticalCount = data.getUint32(offset, Endian.little,);
    offset += 4;
    final verticalSpaces = <double>[];
    for (int i = 0; i < verticalCount; i++) {
      verticalSpaces.add(data.getFloat64(offset, Endian.little,),);
      offset += 8;
    }
    final horizontalCount = data.getUint32(offset, Endian.little,);
    offset += 4;
    final horizontalSpaces = <double>[];
    for (int i = 0; i < horizontalCount; i++) {
      horizontalSpaces.add(data.getFloat64(offset, Endian.little,),);
      offset += 8;
    }


    final strokeCount = data.getUint32(offset, Endian.little,);
    offset += 4;
    final strokes = <Stroke>[];

    for (int i = 0; i < strokeCount; i++) {
      // length of the stroke block
      final strokeLength = data.getUint64(offset, Endian.little,);
      offset += 8;
      // Stroke Bytes
      final strokeBytes = bytes.sublist(offset, offset + strokeLength,);
      offset += strokeLength;
      final stroke = Stroke.fromBytes(strokeBytes,);
      strokes.add(stroke);
    }

    final backgroundStrokeCount = data.getUint32(offset, Endian.little,);
    offset += 4;
    final backgroundStrokes = <Stroke>[];
    for (int i = 0; i < backgroundStrokeCount; i++) {
      final strokeLength = data.getUint64(offset, Endian.little,);
      offset += 8;
      final strokeBytes = bytes.sublist(offset, offset + strokeLength,);
      offset += strokeLength;
      final stroke = Stroke.fromBytes(strokeBytes,);
      backgroundStrokes.add(stroke);
    }

    final imageCount = data.getUint32(offset, Endian.little,);
    offset += 4;
    final images = <Uint8List>[];
    for (int i = 0; i < imageCount; i++) {
      images.add(bytes.sublist(offset, offset + ImageModel.encodedLength));
      offset += ImageModel.encodedLength;
    }

    Uint8List? backgroundImage;
    PdfBackground? pdfBackground;
    final backgroundKind = data.getUint8(offset);
    offset += 1;
    if (backgroundKind == 1) {
      backgroundImage = bytes.sublist(offset, offset + ImageModel.encodedLength);
      offset += ImageModel.encodedLength;
    } else if (backgroundKind == 2) {
      pdfBackground = PdfBackground(
        blockID: data.getUint64(offset, Endian.little),
        pageIndex: data.getUint32(offset + 8, Endian.little),
      );
      offset += 12;
    }

    // Pages written before text boxes existed end here.
    final texts = <TextBoxModel>[];
    if (offset < bytes.length) {
      final textCount = data.getUint32(offset, Endian.little);
      offset += 4;
      for (int i = 0; i < textCount; i++) {
        final (text, next) = TextBoxModel.decode(data, offset);
        texts.add(text);
        offset = next;
      }
    }

    for (final stroke in strokes) {
      stroke.meshPoints;
    }
    for (final stroke in backgroundStrokes) {
      stroke.meshPoints;
    }

    final page = PageModel(
      strokes: strokes,
      backgroundStrokes: backgroundStrokes,
      pageHeight: pageHeight,
      pageWidth: pageWidth,
      pageColor: pageColor,
      pageID: pageID,
      verticalSpaces: verticalSpaces,
      horizontalSpaces: horizontalSpaces,
      pdfBackground: pdfBackground,
      texts: texts,
    );
    return (page: page, images: images, backgroundImage: backgroundImage);
  }

  /// Adds the images of a page from [decodeWithoutImages] (on the UI isolate). [readImage]
  /// returns the content of an image block.
  static Future<PageModel> withImages(DecodedPage decoded, Future<Uint8List?> Function(int blockID) readImage) async {
    final backgroundRecord = decoded.backgroundImage;
    if (decoded.images.isEmpty && backgroundRecord == null) return decoded.page;
    final images = [for (final record in decoded.images) await ImageModel.decode(record, readImage)];
    final backgroundImage = backgroundRecord == null ? null : await ImageModel.decode(backgroundRecord, readImage);
    return decoded.page.copyWith(images: images, backgroundImage: backgroundImage);
  }








}