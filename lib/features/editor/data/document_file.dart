import 'dart:typed_data';

import 'package:frognotes/core/bnf/bnf_repository.dart';
import 'package:flutter/foundation.dart' show compute;

import '../models/page/document_model.dart';
import '../models/page/page_model.dart';

/// Glue between the editor models and [BnfRepository]: turns pages into page records and
/// image blocks and back.

/// Encoded pages ready for [BnfRepository.write].
typedef EncodedPages = ({List<BnfPageRecord> pages, Map<int, Uint8List> images});

/// Encodes [pages], skipping placeholder pages (`isTemp`).
Future<EncodedPages> encodePages(Iterable<PageModel> pages) async {
  final records = <BnfPageRecord>[];
  final images = <int, Uint8List>{};
  for (final page in pages) {
    if (page.isTemp) continue;
    final encoded = await page.encode();
    records.add(BnfPageRecord(id: page.pageID, data: encoded.bytes,
        blockIDs: [...encoded.images.keys, ?encoded.pdfBlockID]));
    images.addAll(encoded.images);
  }
  return (pages: records, images: images);
}

/// Decodes page records read from [repository]. Strokes are decoded in a background isolate
/// (R9-07: 8–35 ms per dense page on the tablet's UI thread); images are added afterwards on the
/// UI isolate, they need it for decoding.
Future<List<PageModel>> decodePages(BnfRepository repository, Iterable<BnfPageRecord> records) async {
  final data = [for (final record in records) record.data];
  if (data.isEmpty) return [];
  final decoded = await compute(_decodeWithoutImages, data, debugLabel: 'decodePages');
  return [for (final page in decoded) await PageModel.withImages(page, repository.readImage)];
}

List<DecodedPage> _decodeWithoutImages(List<Uint8List> data) =>
    [for (final bytes in data) PageModel.decodeWithoutImages(bytes)];

/// Creates a new `.bnf` file at [path] holding [doc] and its loaded pages, and returns it opened.
Future<BnfRepository> createDocumentFile(String path, DocumentModel doc, {bool overwrite = false}) async {
  final encoded = await encodePages(doc.pages);
  return BnfRepository.create(
    path,
    metadata: doc.toMetadata(),
    pages: encoded.pages,
    images: encoded.images,
    overwrite: overwrite,
  );
}
