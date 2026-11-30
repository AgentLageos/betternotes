# Architecture

How BetterNotes is put together. These pages describe the code **as it is**; the reasons behind
decisions are in `ROADMAP.md` (decisions D1–D22) and `docs/renderer-design.md` (renderer
history and measurements). The `.bnf` file layout is in `docs/bnf-format.md`.

Diagrams are [Mermaid](https://mermaid.js.org/) and render on GitHub and in most IDEs.

| Page | What it covers |
|---|---|
| [Overview](#overview) (this page) | Layers, folders, who talks to whom |
| [Rust renderer](rust-renderer.md) | The `bn_renderer` crate: page mirror, stroke meshes, chunks, detail levels, threads |
| [Dart ↔ Rust bridge](rust-bridge.md) | The `flutter_rust_bridge` API, data types, call sequences (open page, draw, erase, zoom), build |
| [Documents and storage](documents-and-storage.md) | Riverpod providers, document lifecycle, lazy loading, undo/redo, saving, `.bnf` repository |
| [Editor UI](editor-ui.md) | Editor widget tree, input routing per tool, the two paint layers, the classic renderer |
| [App shell](app-shell.md) | Startup, file manager, settings, PDF import, backup |

Not covered: the platform runners (`android/`, `linux/`, …), the forked Flutter widgets in
`lib/custom_widgets/` (copies of `InteractiveViewer` / `GestureDetector`), generated code
(`lib/src/rust/`, `rust/src/frb_generated.rs`, `lib/l10n/`) and cargokit (`rust_builder/`).

## Overview

```mermaid
flowchart TB
    subgraph UI["Flutter UI (lib/features/*/components, *_screen.dart)"]
        FM["File manager"]
        ED["Editor<br/>EditorScreen → DocumentWidget → PageWidget → DrawerWidget"]
        ST["Settings pages"]
    end

    subgraph STATE["State (Riverpod notifiers)"]
        OD["openDocumentsProvider<br/>activeDocumentProvider"]
        DN["documentProvider(docID)<br/>DocumentNotifier"]
        ES["editorSetupProvider<br/>(tools, colours, widths)"]
        SN["settingsProvider"]
        BK["backupProvider · pdfImportProvider"]
    end

    subgraph DATA["Data (pure Dart, immutable models)"]
        MOD["DocumentModel · PageModel · Stroke · ImageModel<br/>Commands (undo)"]
        STORE["DocumentStore<br/>(save queue, page cache)"]
        BNF["BnfRepository<br/>(.bnf block store)"]
    end

    subgraph RENDER["Rendering (lib/features/editor/rendering)"]
        PR["PageRenderer (interface)"]
        MPR["MeshPageRenderer<br/>(default)"]
        DPR["DartPageRenderer<br/>(classic fallback, raster tiles)"]
    end

    subgraph RUST["Rust crate bn_renderer (rust/src)"]
        API["api::mesh<br/>(bridge functions)"]
        ENG["engine::mesh_page · mesh · dash · marker"]
    end

    FM --> OD
    ED --> DN
    ED --> ES
    ST --> SN
    OD --> DN
    DN --> MOD
    DN --> STORE --> BNF
    DN -- "deltas: show/hide page,<br/>strokes added/removed" --> PR
    PR --- MPR
    PR --- DPR
    MPR -- "flutter_rust_bridge" --> API --> ENG
    ED -. "paints PageMeshes / tiles" .-> RENDER
    SN -. "renderer choice" .-> DN
```

Key rules that shape the code:

- **Dart owns the document** (D4). The renderer only receives changes as deltas and never
  modifies document data. Rust keeps a *mirror* of the open pages, nothing else.
- **Models are immutable** (D1). A change produces a new `PageModel` / `DocumentModel`; an
  unchanged page is the identical object, which saving and painting use to skip work.
- **Everything is keyed by `docID`** (D2), never by list index, so tabs can be added later.
- **Two renderers behind one interface** (D21/D22): the mesh renderer is the default, the
  classic Dart tile renderer is a selectable fallback frozen at the current tools.
- **Units are millimetres** everywhere in models, Rust and painting; the editor's zoom
  transform turns them into pixels.

## Folder map

```
lib/
  main.dart                     startup, ProviderScope, MaterialApp
  core/
    bnf/bnf_repository.dart     .bnf file format (pure Dart)
    backup/                     backup to a user folder (SAF on Android)
    providers/                  global providers (settings, editor setup, platform dirs)
    utils/                      ids, perf log, file export, classic stroke drawing, tile isolates
  features/
    editor/
      editor_screen.dart        zoom/scroll, current page, detail level
      components/               DocumentWidget, PageWidget (input), DrawerWidget (painting), top bar
      editing/                  lasso, partial eraser, line curves (pure geometry)
      models/                   page models, tools, undo commands
      providers/                DocumentNotifier, OpenDocumentsNotifier, EditorSetupNotifier
      data/                     DocumentStore, model ↔ .bnf record encoding
      rendering/                PageRenderer, MeshPageRenderer, DartPageRenderer + tiles, pencil grain
    file_manager/               folder browser, create/rename/move/copy/delete, PDF import
    settings/                   settings model, notifier and pages
  src/rust/                     generated Dart side of the bridge (do not edit)
rust/
  src/api/                      functions exported to Dart
  src/engine/                   the renderer, independent of Flutter
  examples/                     mesh previews and level statistics (cargo run --example)
test/                           Dart tests (storage, undo, tools, mesh pen-up, smoke test)
```
