# Editor UI

The editor screen shows the document of one tab (`Editor(docID)`, see app-shell.md), lets the user zoom and scroll,
routes pointer input to the selected tool and paints each page in two layers.

## Widget tree

```mermaid
flowchart TD
    ED["Editor (editor_screen.dart)<br/>zoom/scroll limits, current page, detail level"]
    ED --> TB["EditorTopBar<br/>tool / colour / width bars, page setup,<br/>undo/redo, save, back (close)"]
    ED --> L["Listener: counts pointers, finger vs. stylus"]
    L --> GD["GestureDetector: double-tap zoom"]
    GD --> CIV["CustomInteractiveViewer<br/>(fork of InteractiveViewer)<br/>CustomTransformationController"]
    CIV --> DW["DocumentWidget<br/>watches documentProvider(docID)"]
    DW --> SPC["spacer: placeholderHeight"]
    DW --> F["PageWidgetFrame (12 px padding) × loaded pages"]
    F --> PW["PageWidget (page_widget.dart)<br/>pointer handling, tool logic,<br/>active / pending / erased / selected strokes"]
    PW --> BG["page Container (colour, shadow)"]
    PW --> PL["Listener (pointer down/move/up)"]
    PL --> DRW["DrawerWidget (drawer_widget.dart)"]
    DRW --> RB1["RepaintBoundary → PagePainter<br/>(page layer)"]
    DRW --> RB2["RepaintBoundary → LivePainter<br/>(live layer)"]
    PL --> SD["SelectionDrawer<br/>lasso outline, handles, selection menu"]
    PW --> ER["eraser circle overlay"]
```

## Zoom, scroll and the current page

`Editor` listens to the transformation controller:

```mermaid
flowchart LR
    T["transform changed<br/>(pan / pinch / double-tap)"] --> A["_onTransformationChanged"]
    T --> B["_updateDetailLevel"]
    A --> C["clamp x: centre the page if it fits,<br/>else keep within the side margins;<br/>y ≤ 0"]
    A --> D{"zoom settled (200 ms)<br/>and ≤ 1 pointer?"}
    D -- yes --> E["page under the screen middle<br/>from pageHeights"]
    E -- changed --> F["DocumentNotifier.setCurrentPageIndex<br/>(moves the loaded window)"]
    B --> G["MeshPageRenderer.levelForScale<br/>→ setLevel(docID, level)"]
```

Page coordinates are millimetres; the viewer's matrix maps them to logical pixels. Painters never
convert units themselves.

## Input routing

`PageWidget` receives raw pointer events for its page (`Listener`, opaque hit test). The stylus
always draws; a finger draws only if the tool has `finger` enabled and it is the only pointer,
otherwise fingers pan and zoom through the viewer.

```mermaid
flowchart TD
    E["pointer down / move"] --> CO{"open line curve<br/>under the touch?"}
    CO -- yes --> CH["drag handle / commit curve"]
    CO -- no --> SA{"selection active?"}
    SA -- "yes (down)" --> SS["handleSelectionStart:<br/>move / rotate / scale handle, menu, or deselect"]
    SA -- no --> K{"stylus, or finger tool<br/>with one pointer?"}
    K -- no --> X["ignored here (viewer pans/zooms)"]
    K -- yes --> TOOL{"selected tool (editorSetupProvider)"}
    TOOL -- PenTool --> PEN["append point to activeStrokes<br/>pen / fountain (pressure) / marker / pencil"]
    TOOL -- ShapeTool --> SH["rebuild shape stroke from start point<br/>(line, rect, circle, polygons)"]
    TOOL -- LineTool --> LN["straight line, or LineCurve (sine, zigzag, dashed)"]
    TOOL -- EraserTool --> EZ["hit test along the path (Dart)<br/>whole strokes → erasedStrokes<br/>partial → cut pieces"]
    TOOL -- SelectionTool --> SL["lasso points → selectionStrokes;<br/>active selection: move / rotate / scale"]
    TOOL -- LaserTool --> LS["LaserTrail.addPoint (fades, never saved)"]
    PEN --> LC["LiveStrokes.changed()<br/>(repaints live layer only)"]
    SH --> LC
    LN --> LC
    SL --> LC
    EZ --> SST["setState (page layer must hide strokes)"]
```

On pointer up the tool's result is committed through `DocumentNotifier.modifyElements` (one undo
step):

| Tool | Committed at pen-up |
|---|---|
| Pen, shape, line | `activeStrokes` → `pendingStrokes` (still painted live) → `modifyElements(add)`; pending strokes are dropped once the renderer shows them. |
| Pen, scratch to erase (option) | A stroke that swings back and forth ≥ 4 times (`isScratch`) over page strokes removes the strokes lying mostly inside it that it touches (`scratchedStrokes`, `editing/scratch_erase.dart`) — `modifyElements(remove)`, one undo step — and isn't drawn. Covering nothing, it stays ink. |
| Line curve | Stays open with handles; committed as a shape stroke on a touch next to it or a tool switch. |
| Eraser | `modifyElements(remove erasedStrokes, images, texts)`; partial eraser also adds the cut pieces at their stroke's position. Text boxes it touches go as a whole. |
| Selection (lasso) | Strokes/images/text boxes inside the lasso (`Lasso.inside`) become the selection; they are hidden on the page and drawn live. Move/rotate are a matrix until pen-up, then applied to the points (and to text boxes' corner and angle); scaling changes font size and width of text boxes (side handles only the width, the text rewraps); delete/copy/colour come from the selection menu. |
| Laser | Nothing; the trail fades in `LaserTrail`. |
| Text | A tap (any pointer; drags still scroll) opens the text box under it or a new one; typing goes into a `TextField` over the box (the box is hidden on the page meanwhile). Closing it — a touch outside, another tool, the app going to the background, leaving the page — commits `modifyElements(addTexts / removeTexts)`: one undo step, an emptied box is removed, an edited one replaces the old one by ID at its place. |

Tools, colours and widths live in `editorSetupProvider` (`EditorSetup`: `tools`, `colors`,
`widths` and the selected indexes), stored in `config/editor_setup.json`. The geometry helpers in
`lib/features/editor/editing/` (`Lasso`, `partial_erase.dart`, `scratch_erase.dart`, `LineCurve`) are pure and tested on
their own.

## Painting: two layers

```mermaid
flowchart TB
    subgraph DrawerWidget
        direction TB
        subgraph PageLayer["RepaintBoundary: PagePainter — repaints when page, meshes/tiles or erased strokes change"]
            P0["PDF page (PdfPageImages: base + zoom detail)"] --> P1
            P1["background line pattern"] --> P2["background image, images<br/>(decoded pictures from DecodedImages)"]
            P2 --> P3["markers: page markers + live markers,<br/>one layer per colour (no darker overlaps)"]
            P3 --> PT["text boxes, above markers like printed text<br/>(laid out a few per frame, TextLayouts)"]
            PT --> P4["ink"]
        end
        subgraph LiveLayer["RepaintBoundary: LivePainter — repaints on every pen move"]
            L1["selection being edited<br/>(with its transform, highlight, images)"] --> L2["live strokes: being drawn, pending<br/>(committed, not yet rendered), erase pieces<br/>— markers skipped, the page layer draws them"]
            L2 --> L3["laser trail"] --> L4["line curve handles"]
        end
    end
    PageLayer --> LiveLayer
```

- PDF backgrounds (M6): `PdfPageImages` (`rendering/pdf_pages.dart`) per page widget holds a
  *base* picture of the whole page at fit-width resolution for this screen (≤ 16 M pixels) and,
  while zoomed in more than 1.2× beyond it, a *detail* picture of the visible part of the page at
  the screen's resolution. Detail is rendered 150 ms after zooming/scrolling rests (one render at
  a time, newer requests replace waiting ones); the base picture shows meanwhile. The editor
  passes its transformation controller down as `EditorViewport`; the page finds its visible part
  with `getTransformTo(null)`. Rendering runs on Rust's pdfium thread, which reads the PDF block
  straight from the `.bnf` (`PdfDocumentPdfs`, reopened after a compaction moved the block).
  Pictures are freed when the page leaves the loaded window.
- Images keep only their file bytes (`ImageModel.bytes`). The decoded
  pictures live in `DecodedImages` (`rendering/decoded_images.dart`): each open document pins the
  images of its loaded pages (decoded ahead, kept); pictures of pages that left the window stay
  in a 64 MB reserve for scrolling back, then are freed with `dispose()`; closing a document frees
  its pictures. Painters look pictures up on every paint and repaint when one is ready.
  Dropped pictures without `dispose()` were never freed (Dart's GC doesn't see their size):
  ~14 MB per PDF page scrolled past, measured on the tablet 2026-11-30.
- Text boxes (`TextBoxModel`, mm like everything on the page) keep their laid-out text
  (`TextPainter`) once made, so repaints only draw it. Laying out a typed page took 6–13 ms on the
  tablet's UI thread, in the frame the page entered the loaded window (1–2 dropped frames per page
  change); `TextLayouts` therefore lays out at most ~2 ms per frame and lets the page skip the
  rest, repainting it in the next frames. Pages entering the window are still off screen, so this
  isn't visible; scrolling the 10-page typed test document showed no frame over budget afterwards.
- The text field for typing is laid out at screen size (font × zoom) and scaled back by 1/zoom
  into the page: inside the zoomed page Flutter would draw its selection handles and menu zoomed
  as well (13× at fit width on the tablet). Its style inherits nothing from the theme (Material's
  0.5 px letter spacing would be 0.5 mm on the page), so the text is pixel-identical while typing
  and on the page (checked on the tablet).
- Pen moves call `LiveStrokes.changed()` instead of `setState`: neither `PageWidget` nor the page
  layer rebuilds (R9-03).
- With the mesh renderer, `PagePainter` gets the page's `PageMeshes` (a `Listenable`) and repaints
  when new meshes arrive; `LivePainter` calls `MeshPageRenderer.paintStroke`, which builds each
  live stroke's mesh with `meshStroke` and caches it until its points change.
- `DrawerWidget._updateHidden` sends the IDs of erased / selected strokes to Rust
  (`setHidden`) so the page meshes leave them out while the live layer draws them (or nothing).
- Markers are the exception to "live strokes go on top": they belong *under* the ink, so with the
  mesh renderer the page layer draws live markers too (it listens to `LiveStrokes.markerChanges`).

## Classic Dart renderer (fallback)

Selected in **Settings → Editor → Renderer**. Same `PageRenderer` interface and the same two
painters; only where the page picture comes from differs.

```mermaid
flowchart LR
    DN["DocumentNotifier"] -->|"showPage / updateStrokes / …"| DPR["DartPageRenderer"]
    DPR --> TR["TileRenderer<br/>queue, pool of 5 jobs"]
    TR -->|"Isolate.run"| ISO["initialize_tiles.dart<br/>stroke outlines per 20 mm tile"]
    ISO --> RAS["rasterize on the UI isolate<br/>(Picture.toImage, scale 20 px/mm)"]
    RAS --> PT["pageTilesProvider<br/>PageKey → PageTiles(grid, version)"]
    PT --> PP["PagePainter draws tile images;<br/>tiles touched by erased strokes are cleared<br/>and their other strokes drawn directly"]
```

It is frozen at the current tools (D21): documents must open, display and edit correctly, but new
visual features (markers' merged look, pencil grain, …) may be mesh-only.

## Where to look

| Question | File |
|---|---|
| Zoom limits, current page detection | `lib/features/editor/editor_screen.dart` |
| What a pointer event does for a tool | `PageWidgetState._pointerMove` / `_pointerUp` in `components/page_widget.dart` |
| What is painted and in which order | `PagePainter`, `LivePainter` in `components/drawer_widget.dart` |
| Selection outline and menu | `components/selection_drawer.dart` |
| Tool settings models | `models/tools/*.dart`, `models/page/editor_setup.dart` |
| Top bar menus (tools, colours, widths, page setup) | `components/top_bar/` |
| Laser fade | `components/laser_trail.dart` |
