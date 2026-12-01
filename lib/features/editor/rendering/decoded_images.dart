import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../models/page/image_model.dart';

/// Decoded pictures of page images, keyed by [ImageModel.pictureID].
///
/// Decoded pictures are big (a PDF page at 432 dpi: 14–70 MB, mostly GPU memory) and Dart's
/// garbage collector doesn't see that size, so pictures that are only dropped stay in memory
/// (measured on the tablet: ~14 MB per PDF page scrolled past, never given back). This cache
/// decides when a picture is freed and frees it with [ui.Image.dispose]:
///
/// - Pictures **pinned** by an owner (each open document pins the images of its loaded pages)
///   are decoded ahead of time and kept while pinned.
/// - Other pictures stay as a **reserve** for scrolling back, up to [reserveBytes]; beyond that the
///   least recently used ones are freed.
///
/// Painters ask [image] on every paint and never keep the picture: a picture freed here while it is
/// still on screen stays valid in the frames already recorded. Notifies when a picture becomes ready.
class DecodedImages extends ChangeNotifier {
  DecodedImages({this.reserveBytes = 64 << 20});

  static final DecodedImages instance = DecodedImages();

  /// Memory for pictures no owner pins.
  final int reserveBytes;

  /// In use order: least recently used first.
  final Map<int, _Entry> _entries = {};
  final Map<Object, Set<int>> _pins = {};

  /// The decoded picture of [model], or null while it is decoded (then listeners are notified when
  /// it is ready) or if it can't be decoded.
  ui.Image? image(ImageModel model) {
    final id = model.pictureID;
    final entry = _entries.remove(id);
    if (entry == null) {
      _decode(id, model.bytes);
      return null;
    }
    _entries[id] = entry;           //most recently used
    return entry.image;
  }

  /// Sets the pictures [owner] needs (replacing what it pinned before) and starts decoding them.
  /// Pictures nobody pins any more move to the reserve.
  void pin(Object owner, Iterable<ImageModel> images) {
    final byID = {for (final image in images) image.pictureID: image};
    final old = _pins[owner];
    if (old != null && setEquals(old, byID.keys.toSet())) return;
    if (byID.isEmpty) {
      _pins.remove(owner);
    } else {
      _pins[owner] = byID.keys.toSet();
    }
    for (final MapEntry(key: id, value: image) in byID.entries) {
      _decode(id, image.bytes);
      _entries[id]!.owner = owner;
    }
    _trim();
  }

  /// [pin] with nothing: everything [owner] pinned moves to the reserve.
  void unpin(Object owner) => pin(owner, const []);

  /// Unpins everything of [owner] and frees the pictures it was the last to pin (also those in the
  /// reserve from earlier pins), unless another owner pins them. For a closed document: its
  /// pictures won't be shown again.
  void release(Object owner) {
    unpin(owner);
    for (final id in _entries.keys.toList()) {
      final entry = _entries[id]!;
      if (entry.owner != owner || _isPinned(id)) continue;
      entry.image?.dispose();
      _entries.remove(id);            //a decode still running is dropped when it finishes
    }
  }

  /// Bytes of decoded pictures: pinned ones and the reserve.
  ({int pinned, int reserve}) get usedBytes {
    var pinned = 0, reserve = 0;
    for (final MapEntry(key: id, value: entry) in _entries.entries) {
      if (_isPinned(id)) {
        pinned += entry.bytes;
      } else {
        reserve += entry.bytes;
      }
    }
    return (pinned: pinned, reserve: reserve);
  }

  /// Whether the picture of [model] is decoded and held (for tests).
  bool isDecoded(ImageModel model) => _entries[model.pictureID]?.image != null;

  /// Whether an owner pins the picture of [model] (for tests).
  bool isPinned(ImageModel model) => _isPinned(model.pictureID);

  bool _isPinned(int id) => _pins.values.any((ids) => ids.contains(id));

  void _decode(int id, Uint8List bytes) {
    if (_entries.containsKey(id)) return;           //decoded, being decoded or failed
    final entry = _Entry();
    _entries[id] = entry;
    unawaited(() async {
      ui.Image image;
      try {
        final codec = await ui.instantiateImageCodec(bytes);
        image = (await codec.getNextFrame()).image;
        codec.dispose();
      } catch (e) {
        print('decoded_images: image $id could not be decoded: $e');
        return;                                     //stays as a failed entry: not tried again
      }
      if (!identical(_entries[id], entry)) {        //dropped meanwhile
        image.dispose();
        return;
      }
      entry.image = image;
      entry.bytes = image.width * image.height * 4;
      _entries[id] = _entries.remove(id)!;          //most recently used
      _trim();
      notifyListeners();
    }());
  }

  /// Frees the least recently used unpinned pictures until the reserve fits. The most recently
  /// used picture is always kept (a painter may have asked for it this frame).
  void _trim() {
    var reserve = usedBytes.reserve;
    if (reserve <= reserveBytes) return;
    final newest = _entries.keys.last;
    for (final id in _entries.keys.toList()) {
      if (reserve <= reserveBytes) break;
      final entry = _entries[id]!;
      if (id == newest || entry.image == null || _isPinned(id)) continue;
      entry.image!.dispose();
      _entries.remove(id);
      reserve -= entry.bytes;
    }
  }
}

class _Entry {
  /// Null while decoding, or if decoding failed.
  ui.Image? image;
  int bytes = 0;

  /// The owner that pinned this picture last (null if never pinned).
  Object? owner;
}
