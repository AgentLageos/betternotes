import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/providers/global_providers.dart';
import '../thumbnails/document_thumbnails.dart';

/// The thumbnail of the note or PDF at [path], framed like a sheet of paper; [placeholder] until it
/// is ready (and if there is none). Fits the page into the space it gets, keeping its aspect.
class DocumentThumbnail extends ConsumerStatefulWidget {
  const DocumentThumbnail({super.key, required this.path, required this.modified, required this.placeholder,
      this.borderRadius = 6});

  final String path;
  /// The file's modification time: a newer one loads the thumbnail again.
  final DateTime? modified;
  final Widget placeholder;
  final double borderRadius;

  @override
  ConsumerState<DocumentThumbnail> createState() => _DocumentThumbnailState();
}

class _DocumentThumbnailState extends ConsumerState<DocumentThumbnail> {
  ui.Image? _image;
  /// Identifies the latest request; older results are dropped.
  int _request = 0;
  Object? _loadedFor;

  @override
  void dispose() {
    _request++;
    _image?.dispose();
    super.dispose();
  }

  void _load(Object what, bool isOpen) {
    if (_loadedFor == what) return;
    _loadedFor = what;
    final request = ++_request;
    final page = ref.read(settingsProvider).thumbnailPage;
    unawaited(ref.read(documentThumbnailsProvider)
        .thumbnail(widget.path, page: page, isOpen: isOpen, wanted: () => mounted && request == _request)
        .then((image) {
      if (!mounted || request != _request) {
        image?.dispose();
        return;
      }
      if (image == null && _image != null) return;      //keep the old one (e.g. the note is open now)
      setState(() {
        _image?.dispose();
        _image = image;
      });
    }));
  }

  @override
  Widget build(BuildContext context) {
    final page = ref.watch(settingsProvider.select((s) => s.thumbnailPage));
    final canonical = p.canonicalize(widget.path);
    final isOpen = ref.watch(tabsProvider.select((t) =>
        t.tabs.any((tab) => tab.isLoaded && tab.docPath != null && p.canonicalize(tab.docPath!) == canonical)));
    _load((widget.path, widget.modified, page, isOpen), isOpen);

    final image = _image;
    if (image == null) return widget.placeholder;
    final scheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(widget.borderRadius);
    return Center(
      child: AspectRatio(
        aspectRatio: image.width / image.height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: scheme.outlineVariant),
            boxShadow: [BoxShadow(color: scheme.shadow.withValues(alpha: 0.12), blurRadius: 4, offset: const Offset(0, 1))],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: RawImage(image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
          ),
        ),
      ),
    );
  }
}
