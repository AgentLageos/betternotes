# Documents and storage

How an open document lives in memory, how changes and undo work, and how it gets to disk.

## Providers

State is held in Riverpod notifiers. Widgets watch providers; notifiers call each other through
`ref.read`.

```mermaid
flowchart TB
    subgraph global["App-wide (lib/core/providers/global_providers.dart and others)"]
        PL["platformProvider<br/>home / current directory"]
        SET["settingsProvider<br/>SettingsNotifier → config/config.json"]
        ESP["editorSetupProvider<br/>EditorSetupNotifier → config/editor_setup.json"]
        MRE["meshRendererEnabledProvider"]
        MCO["meshCoarseOverviewProvider"]
        BKP["backupProvider"]
        PDF["pdfImportProvider"]
    end
    subgraph docs["Documents (lib/features/editor/providers)"]
        OD["openDocumentsProvider<br/>List&lt;docID&gt;"]
        AD["tabsProvider (lib/features/tabs)<br/>which tab shows which docID"]
        DP["documentProvider(docID)<br/>DocumentNotifier → DocumentModel<br/>(autoDispose family)"]
    end
    subgraph render["Renderers (lib/features/editor/rendering)"]
        MPRP["meshPageRendererProvider<br/>one MeshPageRenderer for all docs"]
        DPRP["dartPageRendererProvider"]
        PTP["pageTilesProvider<br/>(classic renderer's tiles)"]
    end

    SET -- "sets on load / change" --> MRE
    SET -- "sets" --> MCO
    MCO --> MPRP
    OD -- "creates + keeps alive" --> DP
    DP -- "renderer chosen at open<br/>from MRE" --> MPRP
    DP --> DPRP
    DPRP --> PTP
    PL --> SET
    PL --> ESP
    PDF --> OD
    BKP -- "whileFilesIdle" --> OD
```

- `documentProvider` is an `autoDispose.family` keyed by `docID`. `OpenDocumentsNotifier` holds a
  `ref.listen` subscription per document (`_keepAlive`), so a document lives exactly from
  `open()` to `close()`, independent of which widgets watch it. That is the basis for tabs (D2).
- A document picks its renderer once, in `DocumentNotifier.renderer` (`late final`); changing
  the setting affects documents opened afterwards.

## Models

All models are immutable (D1): final fields, unmodifiable lists, changes via `copyWith`.

```mermaid
classDiagram
    class DocumentModel {
        int docID
        String pathToFile
        List~int~ pageList  "all page IDs, in order"
        List~double~ pageHeights, pageWidths  "all pages"
        List~PageModel~ pages  "only the loaded window"
        int currentPageIndex  "position in pageList"
        double placeholderHeight
        PageModel defaultPage
        List~Command~ commands
        int commandIndex
        int maxAmountCommands
        String title, author
        DateTime created
        toMetadata() Map
    }
    class PageModel {
        int pageID
        double pageWidth, pageHeight  "mm"
        Color pageColor
        List~Stroke~ strokes  "drawing order, frozen"
        List~Stroke~ backgroundStrokes  "line pattern"
        List~double~ horizontalSpaces, verticalSpaces
        List~ImageModel~ images
        ImageModel? backgroundImage  "e.g. imported PDF page"
        bool isTemp  "placeholder, not loaded"
        encode() / decodeWithoutImages()
    }
    class Stroke {
        int strokeID
        Color color
        double width
        List~PointModel~ points
        StrokeKind kind  "freehand | shape"
        StrokeInk ink  "pen | marker | pencil"
        StrokeDash? dash
        frozen() Stroke
        meshPoints Float32List
    }
    class PointModel {
        Offset pos  "mm"
        double width
    }
    class ImageModel {
        int imageID
        Offset position
        double width, height, rotation
        ui.Image image
    }
    class Command {
        <<abstract>>
        int commandID
    }
    class ModifyElementsCommand {
        int pageID
        added/removed Strokes and Images
        removedStrokeIndexes, removedImageIndexes
        addedStrokeIndexes?
    }
    class ModifyPagesCommand {
        addPages, addPageIndexes
        removePages, removePageIndexes
    }
    DocumentModel *-- PageModel
    DocumentModel *-- Command
    PageModel *-- Stroke
    PageModel *-- ImageModel
    Stroke *-- PointModel
    Command <|-- ModifyElementsCommand
    Command <|-- ModifyPagesCommand
```

IDs (`docID`, `pageID`, `strokeID`, …) come from `IdGenerator.next()`: microsecond timestamps,
strictly increasing within a run.

## Document lifecycle

```mermaid
sequenceDiagram
    participant FM as File manager
    participant OD as OpenDocumentsNotifier
    participant DS as DocumentStore
    participant BR as BnfRepository
    participant DN as DocumentNotifier
    participant R as PageRenderer
    participant ED as Editor

    FM->>OD: open(path) (through tabsProvider.openDocument)
    OD->>DS: DocumentStore.open(path)
    DS->>BR: BnfRepository.open (header, root, metadata, index)
    OD->>OD: read metadata, drop listed-but-missing pages
    OD->>DS: loadPages(stored currentPage; its neighbours start as placeholders)
    OD->>OD: DocumentModel, _opened[docID], keep provider alive
    OD-->>FM: docID
    FM->>FM: the tab now shows docID: Editor(docID)
    ED->>DN: watch documentProvider(docID) → build() takes the opened document
    Note over ED,DN: editing, scrolling (see below)
    ED->>OD: close(docID) (back button / closing the tab, through tabsProvider)
    OD->>DN: closeStore() → save() + store.close(keep pageList)
    DS->>BR: compact if ≥ 10 % reclaimable, close file
    OD->>R: closeDocument(docID)
    OD->>OD: drop keep-alive, remove docID
```

## Lazy loading

Only the pages within `lazyLoadRange` of the current page are in memory: 1 by default (3 pages),
up to 4 (9 pages) with the developer setting "Loaded pages" (`lazyLoadRangeProvider`). The rest of the
document is described by `pageList`, `pageHeights` and `pageWidths`; pages before the window are
replaced by one spacer of `placeholderHeight`.

```mermaid
flowchart LR
    subgraph doc["pageList (whole document)"]
        p0["p0"] --- p1["p1"] --- p2["p2 (current)"] --- p3["p3"] --- p4["p4"] --- p5["p5"]
    end
    subgraph win["pages (loaded window)"]
        w1["p1"] --- w2["p2"] --- w3["p3"]
    end
    p1 -.-> w1
    p2 -.-> w2
    p3 -.-> w3
    p0 -. "placeholderHeight" .-> SP["spacer in DocumentWidget"]
```

```mermaid
sequenceDiagram
    participant ED as EditorScreen
    participant DN as DocumentNotifier
    participant DS as DocumentStore
    participant R as PageRenderer

    ED->>DN: setCurrentPageIndex(i) (scroll settled on another page)
    DN->>DN: new window: kept pages + isTemp placeholders (real size)
    DN->>DS: saveDoc(pages leaving the window)  [not awaited]
    DN->>R: hidePages(pages leaving the window)
    DN->>DN: state = window, placeholderHeight
    DN->>DN: loadWindowPages()  [not awaited]
    DN->>DS: loadPages(placeholder IDs) (waits for queued saves)
    DS-->>DN: decoded pages (strokes decoded in an isolate)
    DN->>DN: replace placeholders still in the state, record real sizes
    DN->>R: showPage(each loaded page of the window)
```

Edits can target pages outside the window (undo of a change on a page that has scrolled away):
`modifyElementsExecute` then reads the page from the file, applies the change and saves it.

## Changes and undo/redo

Every user change goes through two methods per kind:

| Records undo | Applies only (used by undo/redo) |
|---|---|
| `modifyElements(pageID, addStrokes, addImages, removeStrokeIDs, removeImages, {addStrokeIndexes})` | `modifyElementsExecute(...)` |
| `modifyPages(addPages, addPageIndexes, removePageIDs)` | `modifyPagesExecute(...)` |

```mermaid
flowchart TD
    U["user action<br/>(pen-up, erase, selection, page menu)"] --> ME["modifyElements / modifyPages"]
    ME --> CMD["build Command with the removed items<br/>and their indexes"]
    CMD --> PUSH["pushCommands: drop undone commands,<br/>append, trim to maxAmountCommands"]
    PUSH --> EX["…Execute"]
    UNDO["undo()"] --> INV["…Execute with added/removed swapped,<br/>removed items back at their indexes"]
    REDO["redo()"] --> FWD["…Execute as recorded"]
    EX --> APPLY
    INV --> APPLY
    FWD --> APPLY
    APPLY{"page loaded?"}
    APPLY -- yes --> NEW["new PageModel in state"] --> REN["renderer.updateStrokes(added, removed)"]
    APPLY -- no --> FILE["read page from file, apply, saveDoc"]
```

- Changes are **idempotent**: elements are removed by ID and added elements replace ones with the
  same ID, so applying to the file and then to a freshly loaded page is safe.
- Stroke order is kept: removed strokes remember their index and undo inserts them there; the
  partial eraser inserts its pieces at the cut stroke's place (`addStrokeIndexes`).
- `undo`/`redo` run exclusively (`_exclusive`), so a double tap can't apply the same command twice.
- Every async method checks `ref.mounted` after each `await`: the document may have been closed.

## Saving

```mermaid
flowchart LR
    DN["DocumentNotifier<br/>saveDoc(pages)"] --> DS
    subgraph DS["DocumentStore (one per open file)"]
        Q["_saveChain<br/>saves run one after another"]
        C["_stored: pageID → PageModel in the file<br/>(identical object = unchanged, skipped)"]
    end
    DS -->|"encodePages (changed only)"| DF["document_file.dart<br/>PageModel ↔ BnfPageRecord + image blocks"]
    DF --> BR["BnfRepository.write<br/>append blocks + metadata + index + root,<br/>then switch header pointer"]
    BR -->|"garbage ≥ 50 % and ≥ 256 KB"| CP["compact()"]
```

- **When:** pages leaving the loaded window, the save button, closing the editor, edits to pages
  outside the window. There is no timer-based autosave.
- **Metadata at write time:** `save` takes a callback (`state.toMetadata()`) evaluated when the
  write actually happens, so a save queued behind another never writes an outdated page list.
- **Exclusive access:** `DocumentStore.exclusive` runs an action between saves; the backup uses
  it through `OpenDocumentsNotifier.whileFilesIdle` so it never copies a half-written file.
- **Crash safety:** blocks are only appended; the single header pointer is switched last. A crash
  mid-save leaves the previous root valid. Details and byte layout: `docs/bnf-format.md`.
- **Compaction:** automatically after a save when garbage is large; on close when at least 10 %
  is reclaimable, also dropping pages no longer in `pageList` (the undo history that could bring
  them back ends with the document).

## Tests

Storage and editing are covered without a device: `bnf_repository_test`, `document_file_test`,
`document_store_test`, `undo_redo_test`, `random_operations_test` (random edit sequences with
reloads), `stroke_order_test`, `placeholder_size_test`.
