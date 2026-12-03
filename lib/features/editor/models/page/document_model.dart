import 'package:flutter/material.dart';

import 'page_model.dart';
import '../commands/command.dart';
import 'document_view.dart';
import 'package:frognotes/core/utils/id_generator.dart';


/// One open document. Immutable (D1): all fields are final, lists are unmodifiable, changes go
/// through [copyWith].
///
/// [pageList], [pageHeights] and [pageWidths] describe the whole document; [pages] holds only the loaded window
/// around [currentPageIndex] (other pages are not in memory, see `DocumentNotifier`).
class DocumentModel {
  final List<PageModel> pages;
  final String pathToFile;
  final int currentPageIndex;

  final Color docBackgroundColor;

  /// Undo history; [commandIndex] commands are done, the rest can be redone.
  final List<Command> commands;
  final int commandIndex;
  final int maxAmountCommands;
  final int docID;

  final PageModel defaultPage;

  final DateTime created;
  final String author;
  final String title;

  /// Height of the space above the loaded window (pages before it are not built).
  final double placeholderHeight;

  /// Page heights in mm, same order as [pageList].
  final List<double> pageHeights;

  /// Page widths in mm, same order as [pageList]. With [pageHeights], placeholders of pages that
  /// aren't loaded yet get the page's real size (instead of A4).
  final List<double> pageWidths;

  /// IDs of all pages in document order.
  final List<int> pageList;

  DocumentModel({
    required List<PageModel> pages,
    this.pathToFile = '',         //empty until the document is loaded from / saved to a file
    this.currentPageIndex = 0,
    this.docBackgroundColor = Colors.white,
    this.commandIndex = 0,
    this.maxAmountCommands = 10,
    List<Command>? commands,
    PageModel? defaultPage,
    int? docID,
    required this.created,
    required this.author,
    required this.title,
    double? placeholderHeight,
    List<double>? pageHeights,
    List<double>? pageWidths,
    List<int>? pageList,
  }) : pages = List.unmodifiable(pages),
        commands = List.unmodifiable(commands ?? const <Command>[]),
        docID = docID ?? IdGenerator.next(),
        defaultPage = defaultPage ?? PageModel(pageWidth: 210, pageHeight: 297, pageColor: Colors.white),
        placeholderHeight = placeholderHeight ?? 0.0,
        pageHeights = List.unmodifiable(pageHeights ?? const [0.0]),
        pageWidths = List.unmodifiable(pageWidths ??
            List.filled((pageHeights ?? const [0.0]).length, (defaultPage?.pageWidth ?? 210))),
        pageList = List.unmodifiable(pageList ?? const <int>[]);

  DocumentModel copyWith({
    List<PageModel>? pages,
    int? currentPageIndex,
    String? pathToFile,
    Color? docBackgroundColor,
    int? commandIndex,
    List<Command>? commands,
    int? maxAmountCommands,
    int? docID,
    PageModel? defaultPage,
    DateTime? created,
    String? author,
    String? title,
    double? placeholderHeight,
    List<double>? pageHeights,
    List<double>? pageWidths,
    List<int>? pageList,
  }) {
    return DocumentModel(
      pages: pages ?? this.pages,
      currentPageIndex: currentPageIndex ?? this.currentPageIndex,
      pathToFile: pathToFile ?? this.pathToFile,
      docBackgroundColor: docBackgroundColor ?? this.docBackgroundColor,
      commandIndex: commandIndex ?? this.commandIndex,
      commands: commands ?? this.commands,
      maxAmountCommands: maxAmountCommands ?? this.maxAmountCommands,
      docID: docID ?? this.docID,
      defaultPage: defaultPage ?? this.defaultPage,
      created: created ?? this.created,
      author: author ?? this.author,
      title: title ?? this.title,
      placeholderHeight: placeholderHeight ?? this.placeholderHeight,
      pageHeights: pageHeights ?? this.pageHeights,
      pageWidths: pageWidths ?? this.pageWidths,
      pageList: pageList ?? this.pageList,
    );
  }

  /// Page [pageID] if it is in the loaded window and loaded (not a placeholder), otherwise null.
  PageModel? loadedPage(int pageID) {
    for (final page in pages) {
      if (page.pageID == pageID) return page.isTemp ? null : page;
    }
    return null;
  }

  /// ID of the page at [currentPageIndex], or null for an empty document.
  int? get currentPageID =>
      currentPageIndex >= 0 && currentPageIndex < pageList.length ? pageList[currentPageIndex] : null;

  /// The current page if it is loaded. [currentPageIndex] is a position in [pageList], not in
  /// [pages] (the loaded window), so the page is looked up by ID.
  PageModel? get currentPage {
    final id = currentPageID;
    return id == null ? null : loadedPage(id);
  }

  /// Metadata stored in the `.bnf` file (the repository adds `modified`), with the editor's
  /// [view] if there is one.
  Map<String, dynamic> toMetadata({DocumentView? view}) {
    return {
      'title': title,
      'author': author,
      'created': created.toIso8601String(),
      'defaultPage': defaultPage.toJson(),
      'pageHeights': pageHeights,
      'pageWidths': pageWidths,
      'pageList': pageList,
      'currentPage': currentPageIndex,
      if (view != null) 'view': view.toJson(),
    };
  }

  /// Top of page [index] in the document's layout (mm): the pages above it plus their gaps.
  double pageTop(int index) {
    var top = 0.0;
    for (var i = 0; i < index && i < pageHeights.length; i++) {
      top += pageHeights[i] + 2 * DocumentView.pageGap;
    }
    return top;
  }
}