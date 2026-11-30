# Dart ↔ Rust bridge

The Rust crate is called from Dart through [`flutter_rust_bridge`](https://cjycode.com/flutter_rust_bridge/)
(FRB 2.13). Only `MeshPageRenderer` talks to Rust; the rest of the app goes through the
`PageRenderer` interface and never sees the bridge.

```mermaid
flowchart LR
    subgraph Dart
        DN["DocumentNotifier"] -->|PageRenderer calls| MPR["MeshPageRenderer<br/>lib/features/editor/rendering/<br/>mesh_page_renderer.dart"]
        PW["PageWidget / DrawerWidget"] -->|"setHidden, paintStroke,<br/>meshes(key)"| MPR
        EDS["EditorScreen"] -->|setLevel / levelForScale| MPR
        MPR --> GEN["lib/src/rust/api/mesh.dart<br/>(generated)"]
    end
    GEN <-->|"FFI (dart:ffi)"| RGEN["rust/src/frb_generated.rs<br/>(generated)"]
    subgraph Rust
        RGEN --> API["rust/src/api/mesh.rs<br/>static PAGES: MeshPages"]
        API --> ENG["engine::mesh_page / mesh"]
    end
```

## API

All functions are in `rust/src/api/mesh.rs`; Dart names are camelCase (`mesh_open_page` →
`meshOpenPage`). `doc`/`page` are the Dart `docID` / `pageID`.

| Function | Kind | What it does |
|---|---|---|
| `mesh_reset()` | sync | Drops all pages (called when `MeshPageRenderer` is created; Rust survives a hot restart). |
| `mesh_open_page(doc, page, background, strokes)` | sync | Mirrors a page that entered the loaded window. |
| `mesh_close_page(doc, page)` / `mesh_close_document(doc)` | sync | Drops pages (freed on a background thread). |
| `mesh_add_strokes(doc, page, strokes, positions) → version` | sync | Adds/replaces strokes; `positions` empty = on top, else the index of each stroke in the list after the change. |
| `mesh_remove_strokes(doc, page, ids) → version` | sync | Removes strokes by ID. |
| `mesh_set_hidden(doc, page, ids) → version` | sync | Replaces the set of strokes not to draw (being erased / moved). |
| `mesh_set_background(doc, page, strokes) → version` | sync | Replaces the line pattern. |
| `mesh_fetch_page(doc, page, level) → MeshPageData?` | **async** | Builds missing meshes for `level` on a worker thread, returns all chunks. `None` if not open. |
| `mesh_prepare_level(doc, page, level)` | **async** | Builds a level ahead without returning it. |
| `mesh_stroke(stroke, level) → Vec<MeshChunk>` | sync | Mesh of one stroke being drawn, same geometry as the page meshes. |
| `mesh_level_for(px_per_mm, current) → level` | sync | Detail level with hysteresis. |
| `mesh_set_coarse_overview(enabled)` | sync | Developer setting; Dart re-fetches open pages. |
| `renderer_version()` / `init_app()` | sync / init | Wiring check; `init_app` runs in `RustLib.init()` and forwards panics/logs to Dart. |

**Sync vs. async.** Change calls are `#[frb(sync)]`: they run on the Dart UI thread, only store
data and return immediately, so their order is the order Dart made them. Mesh building is the
only expensive work and happens in the two async calls on FRB's worker pool.

**Versions.** Every change returns the page's new `version` (`u64`, `BigInt` in Dart; `0` = page
not open). `MeshPageData.version` says which version a fetch result shows. This is how Dart knows
when a change is on screen and drops results that arrived out of order.

## Data types

```mermaid
classDiagram
    direction LR
    class MeshStroke {
        i64 id
        u32 color  "0xAARRGGBB"
        bool smooth  "freehand"
        bool marker
        bool pencil
        f32 dash_on, dash_off  "dash_off 0 = solid"
        u32 solid_from
        Vec~f32~ points  "x, y, width per point (mm)"
    }
    class MeshPageData {
        u64 version
        u32 level
        u64 build_us, pack_us
        u32 built
        Vec~MeshChunk~ background
        Vec~MeshChunk~ ink
        Vec~MeshChunk~ markers
    }
    class MeshChunk {
        u32 color
        bool pencil
        Vec~f32~ positions  "x, y pairs (mm)"
        Vec~u16~ indices
    }
    MeshPageData *-- MeshChunk
```

| Dart | → Rust | Notes |
|---|---|---|
| `Stroke` | `MeshStroke` | Built by `MeshPageRenderer._strokeData`. `points` is `Stroke.meshPoints`, a `Float32List` cached on frozen strokes (no per-call repacking). `smooth = kind == freehand`. |
| `List<int>` stroke IDs | `Vec<i64>` | Passed as FRB's `Int64List`. |
| `MeshChunk` | `ui.Vertices.raw(triangles, positions, indices)` | Wrapped in `_ColorMesh` with a `Paint` of the chunk colour; disposed when replaced. |

Coordinates stay in millimetres end to end; the canvas transform of the editor scales them.

## Call sequences

### A page enters the loaded window

```mermaid
sequenceDiagram
    participant DN as DocumentNotifier
    participant MPR as MeshPageRenderer
    participant R as Rust (PAGES)
    participant W as Rust worker
    participant PM as PageMeshes (per page)
    participant PP as PagePainter

    DN->>MPR: showPage(key, page)
    MPR->>R: meshOpenPage(doc, page, background, strokes)  [sync]
    MPR->>W: meshFetchPage(doc, page, level)  [async]
    W-->>MPR: MeshPageData (version 1)
    MPR->>PM: _apply(data) → Vertices per chunk
    PM-->>PP: notifyListeners → repaint page layer
    MPR->>W: meshPrepareLevel(level − 1)  [async, result ignored]
```

### Drawing a stroke and pen-up

The live stroke and the committed stroke come from the same Rust function, and the live copy is
kept until the page mesh containing the stroke is on screen. That is why pen-up shows no change.

```mermaid
sequenceDiagram
    participant PW as PageWidget
    participant LP as LivePainter
    participant MPR as MeshPageRenderer
    participant R as Rust
    participant DN as DocumentNotifier

    loop every pointer move
        PW->>PW: append point to activeStrokes
        PW->>LP: LiveStrokes.changed() (no rebuild)
        LP->>MPR: paintStroke(canvas, stroke, docID)
        MPR->>R: meshStroke(stroke, level)  [sync, cached until points change]
        R-->>MPR: chunks
        MPR-->>LP: drawVertices
    end
    Note over PW: pen up
    PW->>PW: activeStrokes → pendingStrokes (still drawn live)
    PW->>DN: modifyElements(pageID, [stroke])
    DN->>DN: undo command, new PageModel
    DN->>MPR: updateStrokes(key, page, added, removed)
    MPR->>R: meshAddStrokes → version v  [sync]
    MPR->>R: meshFetchPage(level)  [async]
    R-->>MPR: MeshPageData (version ≥ v)
    MPR->>MPR: apply meshes, complete waiters ≤ v
    MPR-->>DN: updateStrokes future completes
    DN-->>PW: modifyElements completes
    PW->>PW: drop stroke from pendingStrokes (now in page mesh)
```

### Erasing / moving a selection

```mermaid
sequenceDiagram
    participant PW as PageWidget
    participant DW as DrawerWidget
    participant MPR as MeshPageRenderer
    participant R as Rust
    participant DN as DocumentNotifier

    PW->>PW: eraser hit test in Dart → erasedStrokes
    PW->>DW: rebuild with erasedStrokes
    DW->>MPR: setHidden(key, ids)
    MPR->>R: meshSetHidden → version  [sync]
    MPR->>R: meshFetchPage  [async] → page without those strokes
    Note over PW: selection: hidden strokes are drawn by LivePainter<br/>with the selection's transform (meshes reused while dragging)
    Note over PW: pen up
    PW->>DN: modifyElements(remove ids / add moved or cut strokes)
    DN->>MPR: updateStrokes → meshRemoveStrokes / meshAddStrokes
    DW->>MPR: setHidden(key, {}) when erasedStrokes is cleared
```

### Zooming (detail level)

```mermaid
sequenceDiagram
    participant ED as EditorScreen
    participant MPR as MeshPageRenderer
    participant R as Rust

    ED->>MPR: levelForScale(docID, zoom, devicePixelRatio)
    MPR->>R: meshLevelFor(pxPerMm, current)  [sync]
    R-->>MPR: level
    ED->>MPR: setLevel(docID, level)
    alt level changed
        loop each open page of the document
            MPR->>R: meshFetchPage(level)  [async]
        end
        Note over MPR: pages keep their old meshes until the new ones arrive
    end
```

### Fetch coalescing

`MeshPageRenderer._fetch` runs at most one fetch per page. A change or level switch during a
running fetch only sets a flag; when the fetch returns, one more fetch runs. `PageMeshes._apply`
ignores data older than the shown version (or the same version and level again), and
`_completeWaiters` completes every `updateStrokes` future whose version is now shown.

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Idle
    Idle --> Fetching: _fetch(key)
    Fetching --> FetchingDirty: _fetch(key) again<br/>(change / level switch)
    FetchingDirty --> FetchingDirty: more changes
    Fetching --> Idle: result applied
    FetchingDirty --> Fetching: result applied,<br/>fetch again
```

## Painting the chunks

`PageMeshes` (one per page, a `ChangeNotifier`) holds the current `_ColorMesh` lists and paints
them for `PagePainter`:

| Layer | Method | Drawn as |
|---|---|---|
| Background (line pattern) | `paintBackground` | plain colour |
| Background image, images | (in `PagePainter`) | `drawImageRect` |
| Markers | `paintMarkers*` | see-through (`Stroke.markerOpacity`), merged per colour so overlaps don't darken |
| Ink | `paintInk` | plain colour; pencil chunks with the colour's grain shader (`PencilGrain`) at `Stroke.pencilOpacity` |

Antialiasing comes from Impeller's MSAA; the meshes have no vertex colours or AA fringe.

## Build and code generation

```mermaid
flowchart LR
    A["rust/src/api/*.rs"] -->|flutter_rust_bridge_codegen generate| B["lib/src/rust/**<br/>rust/src/frb_generated.rs"]
    C["rust/ crate"] -->|"cargokit (rust_builder/)<br/>during flutter build"| D["libfn_renderer<br/>.so / .dylib / .dll / static"]
    D -->|"RustLib.init() in main()"| E["Dart app"]
    C -->|"cargo build --release"| F["rust/target/release<br/>(flutter test loads it)"]
```

- After changing anything in `rust/src/api/`, run `flutter_rust_bridge_codegen generate` and
  commit the generated files; CI's `codegen` job fails otherwise.
- `[profile.dev] opt-level = 3`: debug app builds still get optimized Rust (unoptimized was ~3×
  slower).
- Tests that need Rust (`test/mesh_pen_up_test.dart`) load `rust/target/release/`; build it with
  `cargo build --release` in `rust/` first.
