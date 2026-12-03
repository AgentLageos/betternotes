# Rust renderer (`fn_renderer`)

The crate in `rust/` turns strokes into **triangle meshes** that Flutter draws with
`Canvas.drawVertices` (D15). It does not rasterize anything and knows nothing about Flutter:
`engine/` is plain Rust, tested with `cargo test`; `api/` is the thin layer exported to Dart
(see [Dart ↔ Rust bridge](rust-bridge.md)).

## Modules

```mermaid
flowchart LR
    subgraph api["api/ (exported to Dart)"]
        info["info.rs<br/>renderer_version, init_app"]
        apimesh["mesh.rs<br/>MeshStroke · MeshChunk · MeshPageData<br/>static PAGES: MeshPages"]
    end
    subgraph engine["engine/ (no Flutter)"]
        mp["mesh_page.rs<br/>MeshPages: page mirror,<br/>per-level mesh cache, packing,<br/>detail levels"]
        mesh["mesh.rs<br/>stroke → triangles<br/>(smoothing, outline, joins, caps)"]
        dash["dash.rs<br/>cut a stroke into dashes / dots"]
        marker["marker.rs<br/>union of meshes → overlap-free mesh<br/>(i_overlay + i_triangle)"]
        geo["geometry.rs<br/>Point { x, y, width }"]
    end
    apimesh --> mp
    apimesh --> mesh
    mp --> mesh
    mp --> marker
    mesh --> dash
    mesh --> geo
    dash --> geo
```

| File | Responsibility |
|---|---|
| `geometry.rs` | `Point { x, y, width }` in mm. |
| `mesh.rs` | `stroke_mesh` / `stroke_mesh_dashed`: one stroke → `StrokeMesh` (positions, `u32` indices, bounds). `MeshParams` sets tolerance and join angle. |
| `dash.rs` | `pieces()`: cuts the points by arc length into `on`/`off` pieces; `on == 0` gives dots; points from `solid_from` stay solid (arrow heads). |
| `marker.rs` | `merge()`: unites several meshes (non-zero fill) and triangulates again, so every point is covered at most once. Used for markers (per colour per page) and pencil strokes (per stroke). |
| `mesh_page.rs` | `MeshPages`: all open pages, their strokes, hidden set, cached meshes per detail level; `fetch` builds and packs chunks; `level_for*` picks the detail level. |

## One stroke → mesh

`StrokeInput::mesh(params)` in `mesh_page.rs` is the single entry point used for page meshes; the
live stroke (`api::mesh_stroke`) calls the same `stroke_mesh_dashed` with the same params, which
is why a stroke does not change at pen-up.

```mermaid
flowchart TD
    IN["StrokeInput<br/>points (x, y, width), smooth, dash, marker, pencil, color"]
    IN --> D{"dash set?"}
    D -- yes --> CUT["dash::pieces<br/>pieces of on mm, gaps of off mm"]
    D -- no --> ONE["one piece = all points"]
    CUT --> EACH
    ONE --> EACH
    subgraph EACH["per piece: mesh::stroke_mesh"]
        DUP["drop duplicate / non-finite points"]
        DUP --> DP["coarse levels only (tolerance ≥ 0.02 mm):<br/>Douglas-Peucker thins the input points"]
        DP --> SM{"smooth?<br/>(freehand)"}
        SM -- yes --> CR["cubic B-spline over the points<br/>(ends exact), subdivided to tolerance"]
        SM -- "no (shapes, lines)" --> ST["keep straight segments"]
        CR --> OUT
        ST --> OUT["outline: triangle strip with per-point width<br/>bisector normals (miter ≤ 2×),<br/>round join fan at turns above join_angle,<br/>round caps"]
    end
    EACH --> P{"pencil?"}
    P -- yes --> MERGE["marker::merge(&[mesh])<br/>overlap-free (no darker self-overlaps)"]
    P -- no --> SMESH["StrokeMesh"]
    MERGE --> SMESH
```

`MeshParams::for_tolerance` sets everything per detail level: curve/arc tolerance, point
thinning (coarse levels only) and the join angle (0.35 rad fine, 1.2 rad coarse). The same code
builds every level; coarser levels just get fewer points.

## Page mirror (`MeshPages`)

```mermaid
classDiagram
    class MeshPages {
        HashMap~PageKey, Page~ pages  "Mutex, pages behind Arc Mutex"
        AtomicBool coarse_overview
        open_page(key, background, strokes)
        close_page(key) / close_document(doc) / reset()
        add_strokes(key, strokes, positions) u64
        remove_strokes(key, ids) u64
        set_hidden(key, ids) u64
        set_background(key, strokes) u64
        fetch(key, level) PageMeshes
        prepare(key, level)
    }
    class Page {
        u64 version
        Vec~StrokeEntry~ background
        Vec~StrokeEntry~ ink  "drawing order"
        HashSet~i64~ hidden
        HashMap~(level, color), MarkerCache~ markers
        u64 marker_epoch
    }
    class StrokeEntry {
        StrokeInput input
        Option~Arc~StrokeMesh~~ meshes[5]  "one per level, built lazily"
    }
    class StrokeInput {
        i64 id
        u32 color  "0xAARRGGBB"
        bool smooth, marker, pencil
        Option~Dash~ dash
        Vec~Point~ points
    }
    class MarkerCache {
        Vec~i64~ ids
        Vec~ColorChunk~ chunks
    }
    class PageMeshes {
        u64 version
        usize level
        Vec~ColorChunk~ background
        Vec~ColorChunk~ ink
        Vec~ColorChunk~ markers
        build_us, pack_us, built  "measurements"
    }
    class ColorChunk {
        u32 color
        bool pencil
        Vec~f32~ positions  "x, y pairs"
        Vec~u16~ indices
    }
    MeshPages "1" o-- "*" Page : PageKey = (docID, pageID)
    Page "1" *-- "*" StrokeEntry
    Page "1" *-- "*" MarkerCache
    StrokeEntry *-- StrokeInput
    MeshPages ..> PageMeshes : fetch()
    PageMeshes *-- ColorChunk
```

- **Change calls only store data.** `add_strokes`, `remove_strokes`, `set_hidden`,
  `set_background` edit the page under its lock, bump `version` and return it. A new or replaced
  stroke is a fresh `StrokeEntry` without meshes; other strokes keep theirs. `0` means the page
  is not open.
- **Ordering.** `ink` is the drawing order. `add_strokes` with `positions` inserts strokes at
  their index (undo of an erase puts strokes back between others); without, new strokes go on
  top and an existing ID is replaced in place.
- **Hidden strokes** stay in the mirror but are skipped when packing (strokes being erased, or
  selected and moved: Dart draws those itself).
- **Freeing** a closed page happens on a short-lived `bn-free` thread (`free_later`): dropping
  thousands of allocations took 11–21 ms on the UI thread (R9-07).

## `fetch`: building and packing a page

`MeshPages::fetch(key, level)` runs on a bridge worker thread (it is the only async API call
besides `prepare`). It holds the page lock only for short phases, so Dart's sync change calls
are never blocked by mesh building.

```mermaid
sequenceDiagram
    participant W as worker thread (fetch)
    participant P as Page (Mutex)
    W->>P: lock: collect strokes without a mesh for `level`
    P-->>W: clones of their StrokeInputs
    Note over W: build meshes WITHOUT the lock<br/>(StrokeInput::mesh with params(level))
    W->>P: lock: store meshes (entries changed meanwhile<br/>are rebuilt here, coarse setting checked)
    Note over W,P: still locked
    W->>W: pack background chunks
    W->>W: pack ink chunks (non-marker, not hidden)
    W->>W: group visible markers by colour,<br/>take cached merges whose ids match
    W->>P: unlock (remember version, marker_epoch)
    Note over W: merge uncached marker groups WITHOUT the lock
    W->>P: lock: store merges if marker_epoch unchanged
    W-->>W: PageMeshes { version, level, background, ink, markers }
```

**Packing** (`pack`) turns per-stroke meshes into `ColorChunk`s, one draw call each:

- A chunk has one paint key (colour + pencil flag), at most `CHUNK_VERTICES` (8000) vertices so a
  re-send is cheap (R7-05), hard limit 65535 (16-bit indices; huger strokes are split).
- To keep the picture identical to drawing strokes in order, a stroke may join an *earlier* chunk
  of its colour only if no stroke in the chunks after it overlaps it (bounding boxes, looking back
  at most 64 chunks). This cut draw calls on mixed-colour pages from ~800 to a few (R8-02).
- Markers are not packed: per colour, all visible markers of the page are merged into one
  overlap-free mesh (`marker::merge`) and returned in `markers`, drawn see-through under the ink.
  Merges are cached per (level, colour) until a marker of that colour changes.

## Detail levels

Five levels (`LEVELS = 5`), chosen from device pixels per mm (`zoom × devicePixelRatio`).
Each level's tolerance keeps the geometric error ≤ 0.4 device px at the largest scale it is used
at; level 0 is the finest.

| Level | Device px / mm | Typical use |
|---|---|---|
| 0 | ≥ 20 | zoomed far in (max zoom 16 × DPR 2.5 = 40) |
| 1 | 10 – 20 | default before the editor reports its zoom |
| 2 | 5 – 10 | fit-width on a tablet |
| 3 | 2.5 – 5 | zoomed out ("overview", optionally coarser) |
| 4 | < 2.5 | far out |

```mermaid
stateDiagram-v2
    direction LR
    [*] --> Shown: fetch(level)
    Shown --> Shown: zoom inside range ± 10 %<br/>(hysteresis, level_for_current)
    Shown --> Fetching: zoom leaves range → new level
    Fetching --> Shown: new PageMeshes arrive<br/>(old level stays visible until then)
    Shown --> Prepared: prepare(level − 1)<br/>after each fetch
    Prepared --> Shown: zoom in → fetch is only packing
```

- Meshes are cached per stroke per level, so switching back to a level only re-packs.
- With the developer setting *coarse overview*, levels ≥ 3 use 1 px error and no round joins
  (about half the vertices); toggling it drops only those levels' meshes.

## Threads and locking

| Who | Thread | Holds |
|---|---|---|
| Change calls (`mesh_add_strokes`, …) and `mesh_stroke` | Dart UI thread (sync FRB calls) | global map lock briefly, then the page lock briefly |
| `mesh_fetch_page`, `mesh_prepare_level` | FRB worker pool | page lock only while collecting / storing / packing; mesh building and marker merging run unlocked |
| Freeing closed pages | `bn-free` thread | nothing |

Races are resolved by data, not by blocking: `fetch` re-checks entries it built against the
current inputs, `marker_epoch` discards merges built from stale strokes, and Dart drops results
whose `version` is older than what it shows.

## Testing and tools

- `cargo test` in `rust/`: geometry invariants (no spikes, caps, smoothing through input points),
  packing draws the same picture as strokes in order (rendered with `tiny-skia`), chunk limits,
  levels and hysteresis, marker/pencil overlap-freedom.
- `cargo run --example mesh_preview` renders meshes to a PNG; `level_stats` / `level_compare`
  print vertex counts and differences per level.
