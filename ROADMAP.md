# FrogNotes Roadmap

This file is the single source of truth for planned changes. It is written for both humans and
AI assistants working on the repo in later sessions: read it before starting work, update item
status when work is done, and record new decisions in the "Decisions" section.

- Item status: `[ ]` open, `[~]` in progress, `[x]` done, `[-]` dropped (with reason)
- Item IDs (`P1-03`) are stable; reference them in commit messages.
- `file:line` references point to commit `bbefaa3` and will drift as the code changes.
- Priority tags: **(high)** = Android/Linux or data safety, **(low)** = other platforms / polish.

---

## Ground rules

- **No feature may lose or corrupt document content** (lazy loading, saving, compaction,
  undo/redo, page operations, renderer). The file format itself may change freely during alpha
  (see below). Features that store new data extend the save → load round-trip test; changes to
  saving, lazy loading or undo come with a reload test.
- **Changes go through a PR into `master`; CI checks must pass** (D19). No direct pushes.
- **Keep the `print` calls for now.** They are used for debugging. Do not remove or replace them
  unless this rule is changed here.
- **All comments in English.** German comments get translated (P2-04), new comments are English.
- **No backwards compatibility needed** for `.bnf` files. The format can change freely; no
  migration code. (Revisit before the first real release.)
- **Design for tabs.** Multiple open documents (tabs) are a planned feature. Never address a
  document by list index; always by a unique `docID`.
- **Platforms:** Android and Linux are high priority. Windows, macOS, iOS and web must keep
  working but get less attention.
- Discuss larger changes before implementing them.
- **Renderer work follows `docs/renderer-design.md` §4** (all points decided 2026-11-26). Changing
  any of those decisions needs a discussion with the project owner first. Every gate is measured in
  a throwaway benchmark before the matching app code is written. Read that file's "What not to do
  again" first.

---

## Decisions

| # | Decision | Reason |
|---|----------|--------|
| D1 | `DocumentModel`, `PageModel` and friends become immutable (final fields, changes only via `copyWith` producing new objects and new lists). Hand-written, no `freezed`. | In-place mutation is shared between current state, old Riverpod state and undo history; main cause of broken undo/redo. No build step wanted. |
| D2 | Per-document state keyed by `docID` (one notifier per open document). | Makes tabs a UI-only addition later. |
| D3 | **(renderer: all of D3, D5–D8, D11–D14 are open again, see `docs/renderer-design.md` §4)** Renderer is rewritten in Rust (`flutter_rust_bridge`). Tile-based concept stays. | Flutter's async image pipeline and isolates make the current tile renderer slow and workaround-heavy. |
| D4 | Dart owns the page data. Rust holds a render mirror updated via deltas (add/remove strokes etc.). | Keeps document logic and undo in one place (Dart), renderer stays replaceable. |
| D5 | **(replaced 2026-11-26 by D15)** Rust returns RGBA pixel buffers; Dart creates `ui.Image` via `decodeImageFromPixels`. No external textures for now. | Works on all platforms incl. web, no platform glue. With CPU rasterization the GPU upload is needed anyway, so textures would gain little. |
| D6 | **(replaced 2026-11-26 by D15)** Rasterizer: `tiny-skia` (CPU only). | GPU stacks are unreliable, especially on Linux. Tiles parallelize well on CPU. |
| D7 | Rust draws everything, including the stroke currently being drawn. | Same code for live and committed strokes, so no visible switch from vector to raster. Gated by a latency measurement (R2-04). |
| D8 | Imported PDFs are stored as original bytes inside the `.bnf` and rendered on demand by pdfium in Rust (own bindings of the few functions used, loaded with `libloading`; prebuilt binaries from pdfium-binaries via `tool/fetch_pdfium.sh`, 2026-12-02). | Text/vector information preserved, sharp at every zoom, instant import, small saves, lossless PDF export later. pdfium is BSD/Apache (compatible with MIT); MuPDF (AGPL) and Poppler (GPL) are not. |
| D9 | `.bnf` stays an append-only block store with an index, generalized to typed entries (page / pdf / image). | The existing lazy-loading design fits embedded blobs naturally. |
| D10 | Rust code documented at a medium level: the Dart/Rust API is explained, internals get normal comments. | |
| D11 | **(suspended, to be rediscussed)** The whole editor canvas is drawn by Rust, including the stroke being drawn, selections, previews and images. Flutter only draws UI chrome (toolbars, menus, dialogs). Supersedes the staged R1/R2 split. | Wet and dry ink must come from one renderer, or the handoff at pen-up is visible (found in the R1-06 texture spike). See `docs/renderer-design.md`. |
| D12 | **(dropped 2026-11-26: canvas stays inside Flutter, `docs/renderer-design.md` 4.3)** On Android the canvas is a native surface: `SurfaceControl` layers (paper colour layers, dry buffer, front-buffered wet layer), not a Flutter texture. Replaces D5 for Android. | Low-latency ink needs a front buffer outside the app's frame pipeline; layer changes (pen-up handoff, buffer + geometry) are atomic in one transaction. |
| D13 | **(suspended, to be rediscussed)** Canvas input (pen and fingers) goes from the platform straight to Rust; Rust owns zoom/scroll and page layout and reports finished strokes and the current page to Dart. Dart still owns document data and undo (D4). | Pen latency; nothing drawn by Flutter can drift against the canvas. |
| D14 | **(obsolete 2026-11-26 with D12/D15)** Linux shows the Rust canvas through a Flutter texture (no front buffer). | Lower priority platform; latency matters less with mouse/desktop tablets. |
| D15 | Strokes are GPU triangle meshes drawn by Flutter (`Canvas.drawVertices`, current transform each frame); live and finished strokes share mesh code and draw call. Android first; antialiasing via Impeller MSAA. Linux antialiasing deferred. | Benchmark on the Pad 6 passed all gates (no lost frames during 1×↔8× zoom on a 3000-stroke page, smooth edges, no flicker after drawing). See `docs/renderer-design.md` 4.4–4.5. |
| D16 | Android first for the renderer; Linux must keep working but may lag behind (e.g. jagged edges). | Decided with the project owner 2026-11-26. |
| D17 | CI runs on GitHub-hosted runners. Reconsider a self-hosted runner only if build times become a problem. | Free for public repos, nothing to maintain, safe to run on PRs from forks (a self-hosted runner would run fork code on the owner's server). |
| D18 | CI pins the Flutter version (`FLUTTER_VERSION` in the workflow files) to the one used locally. | A new Flutter release must not break CI builds without a visible change in the repo. |
| D19 | `master` is protected by a ruleset: PR required, `checks` must pass, no bypass. No review approval required (single developer). Builds only run on `master`, `v*` tags and manually. | Nothing reaches `master` without passing tests; feature branches get checks on every push. Decided with the project owner 2026-11-27. |
| D20 | Document integrity is protected by tests that are independent of the file format (round trips, operation sequences with reload) and target behavior, not internals. | The format may still change (alpha); the content must never get lost. |
| D21 | The mesh renderer becomes the default. The old Dart renderer is cleaned up and kept permanently as a fallback, selectable by hand in the settings (no automatic switching). It is frozen at the current tools: documents must open, display and edit correctly and lose no data; new visual features (highlighter, PDF backgrounds, partial eraser, …) may be mesh-only and degrade gracefully there. Replaces "delete the old renderer" (R5-03, design doc §4.13). | A known-good renderer to switch to if the mesh renderer misbehaves on a device, without doubling the work for new features. Decided with the project owner 2026-11-27. |
| D22 | The mesh renderer is the default on all platforms now, before the R11-01 tablet check and R5-01, with the renderer choice as a normal setting (R11-02). Settings from before (`meshRenderer`) are ignored, so every device starts on mesh once. | The project owner uses it in normal use and finds it "working pretty nicely"; the classic renderer stays selectable if a device misbehaves. Decided with the project owner 2026-11-29 (changes §4.13 and the order in M4/M5). |

---

## Architecture notes (historical, as of bbefaa3)

The state before Phase 1. Much of it has changed since (GoRouter removed in P4-05, tile renderer
replaced by the mesh renderer in Phase 5, `.bnf` v2). For the current architecture see
`docs/architecture/README.md`.

- Flutter app, Riverpod (`flutter_riverpod` 3) for state, GoRouter for two routes, plain
  `Navigator` elsewhere.
- `lib/features/editor/providers/documents_notifier.dart` (~2600 lines) contains document state,
  undo/redo, lazy page loading, the isolate pool, `.bnf` reading/writing and compaction.
- Lazy loading: only pages within `lazyLoadRange` (1) of the current page are loaded;
  others are `PageModel(isTemp: true)` placeholders. `DocumentModel.pageList` (all page IDs) and
  `pageHeights` describe the whole document; `pages` holds only the loaded window.
- Page units are millimetres (A4 = 210 × 297).
- Rendering: pages are split into 20×20 mm tiles (`tile2.dart`), each rasterized at a fixed scale
  of 20 (400×400 px). An isolate computes stroke outlines (`core/utils/isolates/initializeTiles.dart`),
  the main thread rasterizes (`renderAfterIsolate` → `picture.toImage`). The active stroke is drawn
  by `page_widget.dart` via `setState` on every pointer move.
- `.bnf` v1 layout: header (`u64 version`, `u64 rootOffset`), then append-only blocks
  (`u64 length` + data). Each save appends changed page records, a JSON metadata block, an index
  (`u32 count`, entries of `u64 pageID, u64 offset, u64 length`) and a root
  (metadata offset/length, index offset/length), then overwrites the root offset in the header.
  `compactDoc` rewrites the file without garbage.
- `lib/custom_widgets/custom_gesture_detector.dart` and `custom_interactive_viewer.dart` are
  forked copies of Flutter framework files.

---

## Phase 1: Data-safety fixes (high)

Small, urgent fixes for bugs that can lose or corrupt data.

- [x] **P1-01** PDF import can overwrite the source PDF or an existing note
  (`file_manager_list.dart:213`). The `.pdf` check is case-insensitive but
  `path.replaceFirst('.pdf', '.bnf')` is not, so `Scan.PDF` gets overwritten with `.bnf` data.
  An existing `name.bnf` is overwritten without asking. Fix: build the target path with
  `package:path` (`setExtension`), and pick a free name (`name (1).bnf`) or ask if it exists.
- [x] **P1-02** Give documents real unique IDs. `docID` defaults to `0`
  (`document_model.dart:72`), and `DocumentModel.copyWith` (`:80`) doesn't copy `docID` or
  `maxAmountCommands`, resetting them on every update. Use `IdGenerator.next()` and copy all fields.
- [x] **P1-03** Stop passing `docIndex` where a `docID` is expected
  (`file_manager_list.dart:271,272,283`, `_importPdf`; also `loadDoc2(path, 0)` and
  `updateIsolatedPages(0)` at `:88-89`). Only works today because every `docID` is 0.
  Audit all callers of `DocumentsNotifier`; long-term all APIs take `docID` (see P4-03).
- [x] **P1-04** The save queue loses the document ID (`documents_notifier.dart:1551`):
  pages queued during a running save are later saved under whatever `docID` the next call uses.
  Queue entries must carry their `docID`.
- [x] **P1-05** `setDefaultPage` never assigns `state` and does nothing (`documents_notifier.dart:222`).
- [x] **P1-06** `modifyPagesExecute` discards the result of `p.copyWith(pageID: IdGenerator.next())`
  (`documents_notifier.dart:310`), so duplicate page IDs (and the duplicate-key red screen)
  can still occur.
- [x] **P1-07** `modifyPagesExecute` removes several entries from `pageHeights` by index in a loop
  without accounting for the shift after each removal; an index of `-1` crashes it
  (`documents_notifier.dart:339`). Remove by ID or remove indices in descending order.
- [x] **P1-08** Add `mounted` / `context.mounted` checks wherever `BuildContext` is used after an
  `await` (e.g. `Navigator.pushReplacement` after `loadDoc2`, `file_manager_list.dart:91`).
- [x] **P1-09** PDF page size conversion is wrong: `page.height / 3` (`file_manager_list.dart:246`)
  gives roughly mm but A4 becomes 198×280. Use `points × 25.4 / 72`.

**Phase 1 notes (done):**
- P1-01: existing target names get a ` (n)` suffix (no dialog).
- P1-02/03: every `DocumentModel` gets `IdGenerator.next()`; `loadDoc2(path)` returns the new
  `docID` (a document gets a new ID on every load). All `DocumentsNotifier` methods that took a
  `docIndex` now take a `docID`; UI code uses `DocumentsNotifier.currentDocID` (single-document
  stand-in until P4-03). Removed the global `docID = 0` in `page_setup_menu.dart`.
- P1-04: pages queued for a document that is no longer open are dropped with a print instead of
  being written into another document's file. Still open: `saveAsBnf` returns before queued saves
  run, so the back button can compact/clear while a save is pending (look at this in P3-04/P3-07).
- PDF import now runs behind a loading page that can't be closed with back, and only one import
  can run at a time. Before, a second import started meanwhile replaced the first import's document
  (found on a tablet: first file left incomplete). Errors show the import error dialog.
- Isolate result handlers now tolerate a closed document (previously `state[-1]`, which would
  also have left the isolate slot marked busy).

---

## Phase 2: Cleanup and tooling

Mechanical work that makes the rest easier. **Prints stay** (see Ground rules).

- [x] **P2-01** Enable stricter lints in `analysis_options.yaml` (currently an empty `rules:`), e.g.
  `use_build_context_synchronously`, `depend_on_referenced_packages`, `unawaited_futures`,
  `prefer_final_fields`. Do **not** enable `avoid_print` yet. Fix what the analyzer reports.
- [x] **P2-02** Dependencies:
  - move `flutter_colorpicker` from `dev_dependencies` to `dependencies` (used in `lib/`)
  - remove `provider` (redundant with Riverpod; used in `file_manager_list.dart`, `color_selector_bar.dart`)
  - remove unused `file_manager` and `image`
  - pin `intl` instead of `any`
  - check `flutter pub outdated` and upgrade (`go_router` etc.)
  - replace deprecated `Color.value`
- [x] **P2-03** Delete commented-out code (~3000 lines) and dead fields/classes:
  `busy`, `requested`, `requestID`, `requestedDocIDs`, `requestedPageIDs`, `isolateRunning`,
  `didRedo`, `NavigatonStateNotifier` (never used), commented-out providers in `global_providers.dart`.
  Commented-out `print` lines may be deleted; active `print` calls stay.
- [x] **P2-04** Translate all German comments to English. Files with German text (comments
  and/or strings): `documents_notifier.dart`, `document_model.dart`, `page_model.dart`,
  `file_manager_list.dart`, `file_manager_screen.dart`, `file_manager_top_bar.dart`,
  `developer_settings.dart`, `design_settings.dart`, `color_picker.dart`, `selection_drawer.dart`,
  `editor_top_bar.dart`, `editor_top_bar_panel.dart`, `tool_selector_bar.dart`.
- [x] **P2-05** Rename versioned names once the old variants are gone: `isolatePageTiles5`,
  `setCurrentPageIndex3`, `_handleMessage2`, `loadPages2`, `loadDoc2`, `saveDoc2`,
  `drawStrokes2`, `tile2.dart`, `_isolateEntry1`.
- [x] **P2-06** Merge the duplicated startup logic in `main.dart`: `main()` and `RestartWidget`
  both resolve directories with different fallbacks (`currentDirectory` falls back to
  `homeDir/betternotes` in one place and `homeDir` in the other). `RestartWidget` ignores its
  `child`, so the `ProviderScope` in `main()` (`main.dart:49`) is dead. One init function, one scope.
- [x] **P2-07** Fix inconsistent SharedPreferences keys (`homeDirectory` vs `home_directory`,
  `platform_notifier.dart:53`).
- [x] **P2-08** Move hard-coded UI strings into l10n (~18, e.g. PDF import dialogs in
  `file_manager_list.dart`). Includes the TODO item "localization for pdf import".
- [x] **P2-09** Use `package:path` for all path handling instead of `'/'` and `split('/')`
  (Windows support). **(low)**
- [x] **P2-10** Remove the hard-coded Android default `pathToFile`
  (`/storage/emulated/0/...`, `document_model.dart:53`).
- [x] **P2-11** Make `IdGenerator` web-safe: it produces values around 1.7e18, beyond the 2^53
  exact-integer limit in JS. **(low)**

**Phase 2 notes (done):**
- P2-01: `avoid_print: false` is set explicitly (flutter_lints enables it by default). Added
  `unawaited_futures` and `prefer_final_fields`. Every unawaited future was either awaited or marked
  `unawaited(...)` on purpose (pen-up save, page loading/saving while scrolling, isolate scheduling).
  Found on the way: two theme color handlers restarted the app before the new color was saved;
  a debug overlay compared a `PageModel` with an `int`; `LineTool.copyWith` ignored the line type.
  Analyzer issues: 511 -> 65. Left on purpose: `Radio` -> `RadioGroup` and `Matrix4.translate/scale`
  deprecations (UI refactors), `FilePicker.getDirectoryPath` (its replacement `pickDirectory` returns
  a `content://` URI on Android that `dart:io` can't write to; revisit with P6-03), and everything in
  `lib/custom_widgets/` (P6-02).
- P2-02: upgraded go_router 18, file_picker 13, permission_handler 13, package_info_plus 10,
  cupertino_icons 2. file_picker 13 returns `content://` URIs on Android, so file import now streams
  `readAsByteStream()` instead of copying a path. Removed `image` (dimensions come from the decoded
  `ui.Image`). Added `vector_math` (imported directly). `pdfx` still applies the Kotlin Gradle Plugin;
  Flutter warns about built-in Kotlin until it is removed (R3-06).
- P2-03: removed ~930 lines of commented-out code (not ~3000; most comments were real documentation)
  and dead members: `NavigatonStateNotifier` + `NavigationState`, unused developer-settings path UI
  code, `_requestPermission`, `_pickColor`. The byte layout comments of the `.bnf` code were kept.
- P2-06: `loadStartupConfig()` in `main.dart` is used at startup and on restart; one ProviderScope.
- P2-07: shared keys are in `lib/core/utils/pref_keys.dart`; the unused `setPrefs` with the wrong key
  was removed.
- P2-08: ~25 strings moved to l10n (en/de). `ListTile(title: Text('Info 2'))` in
  `page_setup_menu.dart` is still a visible placeholder.
- P2-09: also fixed copying a file without extension (crashed) and the root check (`'/'`).
- P2-11: IDs are now `ms * 1000 + counter` (~1.8e15 < 2^53), strictly increasing.
  Note for web: `.bnf` uses `getUint64`, which dart2js doesn't support; web needs more work anyway.
- `tile2.dart` is now `tile.dart`, `initializeTiles.dart` is now `initialize_tiles.dart`
  (R5-03 updated).

---

## Phase 3: Tests, file format v2, repository layer

- [x] **P3-01** Replace the default counter test in `test/widget_test.dart` (it fails against this app).
- [x] **P3-02** Pure-Dart tests for `.bnf`: save → load round trip, append → load, compaction,
  corrupted/truncated files.
- [x] **P3-03** Tests for undo/redo, especially page add/delete followed by undo and redo
  (currently broken, see P4-02).
- [x] **P3-04** Extract all file I/O from `DocumentsNotifier` into a `BnfRepository`
  (open, read page, write pages, compact, close). The notifier only talks to the repository.
- [x] **P3-05** `.bnf` format v2 (no migration from v1 needed):
  ```
  Header:  magic "BNF\0" | u32 version = 2 | u64 rootOffset
  Blocks:  [u64 length | data] ...   append-only, never modified
  Index:   u32 count | entries of (u8 type | u64 id | u64 offset | u64 length)
           type = page | pdf | image
  Root:    u64 metadataOffset | u64 metadataLength | u64 indexOffset | u64 indexLength
  ```
  The magic marker allows rejecting non-`.bnf` files cleanly.
- [x] **P3-06** Range reads with `RandomAccessFile` instead of `readAsBytes()` on the whole file
  (`documents_notifier.dart:1055,1284,2053`). Required before PDFs are embedded (R3), otherwise
  every page load reads the whole PDF into memory.
- [x] **P3-07** Crash-safe save order: write new blocks → flush → update the root pointer → flush.
  Currently the root pointer is written before anything is flushed.
- [x] **P3-08** Compaction writes a new file and atomically renames it over the old one;
  copies large blocks in chunks; drops blocks no longer referenced by any page.
  Notify the renderer afterwards (block offsets change).
- [x] **P3-09** Automatic compaction when the garbage share exceeds a threshold (e.g. 50%) and
  when a document is closed. Today it only runs on the save button and after PDF import.
- [x] **P3-10** Store user-inserted images as separate `image` blocks (deduplicated by content
  hash) instead of PNG inside the page record. Today each save of a changed page re-encodes the
  PNG and appends a full copy.
- [x] **P3-11** Write `docs/bnf-format.md` describing format v2.

**Phase 3 notes (done):**
- `lib/core/bnf/bnf_repository.dart`: pure-Dart `BnfRepository` (one per open file) with
  `create/open/readPages/readImage/write/compact/reclaimableBytes/close`. It works on bytes only;
  `lib/features/editor/data/document_file.dart` converts models (`PageModel.encode/decode`,
  `ImageModel.encode/decode`). All operations on one file run one after another (internal lock).
  Format details in `docs/bnf-format.md`. v1 files show an "could not open note" dialog
  (`BnfFormatException`); old test notes on devices have to be re-created / re-imported.
- `DocumentsNotifier`: `_repositories[docID]`, `loadPages(docID, ids)`, `saveDoc` chains saves per
  document (replaces `_isSaving`/`_saveQueue`; `saveAsBnf` now returns after its write is done, so
  the P1-04 note about the back button is resolved). New `closeDoc(docID)` = save + compact if it
  frees ≥10% + close + clear; used by the back button and PDF import. `compactDoc` is gone.
  `DocumentModel.toBytes/fromBytes/fromBytesToJson` (v1) removed; `toMetadata()` added.
- Metadata-only changes (page order, deleted pages) are now saved; before, a save without a
  changed page wrote nothing.
- P3-08/P3-09: compaction while open (after a save, ≥50% and ≥256 KiB garbage) keeps every
  indexed page, because undo may still need deleted pages. Dropping unreferenced pages/images
  only happens in `closeDoc`. There is no renderer to notify yet; offsets stay inside the
  repository, so R1 must read blocks through it.
- P3-10: page blocks start with the list of image block IDs they use, so compaction finds unused
  images without decoding pages. Image block ID = 53-bit FNV-1a of the encoded bytes. `ImageModel`
  keeps the encoded bytes (original file bytes for inserted images and PDF pages, otherwise a PNG
  encoded once), so saving no longer re-encodes images.
- P3-01/02/03: `test/bnf_repository_test.dart` (18 tests incl. corrupted/truncated files and an
  interrupted save), `test/document_file_test.dart` (models through a real file),
  `test/undo_redo_test.dart` (page add/delete undo/redo, stroke undo/redo, save on close;
  "undo on an unloaded page" is a skipped test for P4-02). The counter test was deleted.
- Tested on the tablet: v1 note shows the error dialog; 369-page PDF import ~24 s, file
  32.0 MB -> 21.9 MB after the close compaction; open ~80 ms; stroke survives close/reopen;
  scrolling through pages without errors.
- Found, not fixed: a PDF import writes metadata + index once per page (quadratic garbage, cleaned
  up by the final compaction). Could batch pages (e.g. save every 20 pages) — moot after R3-04.
  PDF import also keeps every imported page in memory until it finishes (pre-existing).

---

## Phase 4: Immutable models, undo/redo, per-document state

- [x] **P4-01** Make `DocumentModel`, `PageModel`, `Stroke`, `PointModel`, `ImageModel` immutable
  (D1). All fields `final`, lists copied on change, `copyWith` copies every field. Remove all
  in-place mutation in `DocumentsNotifier` (`doc.pages = ...`, `doc.pageList.insert(...)`,
  `doc.commands.removeRange(...)`, `doc.placeholderHeight = ...`, `stroke.width = ...` in
  selection scaling, etc.). Render state (`tiles`, `erasedIDs`) moves out of `PageModel`.
- [x] **P4-02** Rework undo/redo. Known issue: "undo after deleting a page works, redo then breaks
  everything". Causes found:
  - `modifyPages` records `removePageIndexes` as positions in `doc.pages` (the loaded window of
    ~3 pages); undo uses them as positions in the full `pageList`/`pageHeights`
  - `modifyPagesExecute` compares insert positions with `doc.pages.length` instead of `pageList.length`
  - `addCommands` (`documents_notifier.dart:877`) never assigns `state`, works only via mutation
  - undo of a stroke on an unloaded page silently does nothing
  Commands must store page IDs and absolute positions in `pageList`, and work on unloaded pages.
  - [x] partly fixed during Phase 1 testing: the delete button deleted the wrong page (used
    `currentPageIndex` as an index into the loaded window `doc.pages`); `modifyPages` now records
    `pageList` positions; `modifyPagesExecute` inserts into `pageList`/`pageHeights` at the absolute
    position (before, any position beyond the loaded window appended at the end of the document,
    which also affected "add page"). `updateIsolatedPages` wrote a state snapshot back after
    awaiting page loads, reverting undo/redo done meanwhile (page didn't reappear on the second
    undo); it now applies loaded pages to the current state. Undo/redo can't overlap any more.
    Still open: `addCommands` mutation, undo on unloaded pages.
- [x] **P4-03** Per-document state (D2): one notifier per open document keyed by `docID`
  (e.g. a Riverpod family), plus a small "open documents" provider. All APIs take `docID`.
  Goal: tabs become a UI-only change.
- [x] **P4-04** Split `documents_notifier.dart`: document state, undo/redo service, lazy loading,
  repository (P3-04). Rendering moves out entirely (Phase 5).
- [x] **P4-05** Unify navigation: GoRouter everywhere or drop it (currently GoRouter for two
  routes, `Navigator.push` elsewhere; `RouteSaver` relies on route names GoRouter may not set).
- [x] **P4-06** Reload the file manager after importing files / PDFs (from TODO.txt).
  (Files import already reloaded; PDF import now does too and shows a progress bar.)

**Phase 4 notes (P4-01, P4-02 done):**
- P4-01: `PointModel`, `Stroke`, `ImageModel`, `PageModel`, `DocumentModel` have only final fields;
  page/document lists are unmodifiable. Strokes are `Stroke.frozen()` (unmodifiable point list)
  when they enter a page; the stroke being drawn keeps a growable list owned by `page_widget`.
  `frozen()` doubles single-point strokes (the tile code used to append to the stroke itself).
  Selection move/rotate/scale, recolor and the laser fade now build new strokes/images.
  `PageModel.setBackgroundStrokesBySpacing` -> `withBackgroundSpacing` (returns a new page).
- Tiles moved out of `PageModel` into `pageTilesProvider` (`lib/features/editor/rendering/page_tiles.dart`,
  keyed by pageID, with a version counter because grids are updated in place). Tiles are dropped
  when a page leaves the loaded window. `erasedIDs` and `PageModel.rect` removed.
- Bugs found on the way: moving/scaling a selected **image** changed the `ImageModel` in the page and
  the undo history in place; `Stroke.copy()/copyWithID()` dropped `strokeType` (dotted strokes became
  solid when selected); `editor_setup_notifier.setDefaultPage` changed the shared default page.
- Removed dead notifier methods: `setPageHeight`, `addPageExecute`, `addPagesWithID`, `setPage`,
  `setAllPages`, `setNewImage`; `EmptyCommand`.
- P4-02: `addCommands` is immutable (drops undone commands, caps at `maxAmountCommands`).
  `modifyElements`/`modifyElementsExecute` work on pages outside the loaded window (read from the
  file, changed, saved back; a page that is still loading is awaited first). The change is
  idempotent (remove by ID, added elements replace same IDs), so it is also applied to the window if
  the page got loaded meanwhile. Deleting a page that is not loaded reads it from the file so undo
  can restore it. Undo/redo no longer stop at "page not loaded".
- Tests: 30 (undo on an unloaded page, deleting an unloaded page, selection move + undo/redo keeps
  `strokeType`, history cap, model immutability, single-point strokes). Tested on the tablet:
  draw, dot, lasso + move + undo/redo, eraser, shape, line.
- P4-05: GoRouter removed; plain `Navigator` everywhere, `MaterialApp(home: FileManager())`.
  GoRouter only existed to reopen the Settings page after `RestartWidget.restartApp`, which the
  design settings called after every colour change. The restart was needed because
  `design_settings.dart` (and `document_settings.dart`) declared their **own** `settingsProvider`,
  shadowing the global one, so `MaterialApp` never saw the change until a restart reloaded
  `config.json`. Fixed: duplicates removed, colour setters also update the state, theme changes
  apply live. Removed `RestartWidget`, `RouteSaver`/`app_router.dart` and the `lastRoute` pref; the
  app always starts in the file manager. Side effect: open documents no longer get thrown away by a
  theme change.
- P4-03/P4-04: `documents_notifier.dart` (single `List<DocumentModel>` state) replaced by:
  - `providers/document_notifier.dart`: `documentProvider(docID)` (`NotifierProvider.autoDispose.family`),
    one `DocumentNotifier` per open document: element/page changes, undo/redo, lazy-loading window,
    saving. Methods no longer take a docID; async methods check `ref.mounted` after awaits.
  - `providers/open_documents_notifier.dart`: `openDocumentsProvider` (open/close, keeps each document's
    provider alive while open) and `activeDocumentProvider` (document shown in the editor). Tabs only
    need UI on top of these. Both are re-exported from `global_providers.dart`.
  - `data/document_store.dart`: the file behind a document (page loading, chained saves, close with
    compaction).
  - `models/commands/undo_history.dart`: pure push/cap logic.
  - `rendering/tile_renderer.dart`: the isolate pool (one for all documents, returns finished grids).
    Tiles in `pageTilesProvider` are keyed by `(docID, pageID)`.
  Editor widgets get the docID passed down (`DocumentWidget`, `PageWidget`, `EditorTopBar`,
  `EditorTopBarPanel`, `PageSetupMenu`) instead of a hard-coded `docIndex = 0`.
- Bugs found on the way (window index vs. page list position): the lasso read `pages[pageIndex]`
  with a page-list position (wrong page or RangeError from the 2nd page on); the page setup menu and
  the editor's zoom read `pages[currentPageIndex]` the same way. Now looked up by ID
  (`DocumentModel.currentPage`, `loadedPage`). "Apply to this page" in page setup only applied the
  width; now width and height (`setPageSize`), and page heights stay in sync with `pageHeights`.
- Tested on the tablet: open, draw/lasso/move/undo on page 6, close + reopen, PDF import.
- Still open (not command-based): the page setup menu (`setAllPageColors`, `setAllBackgroundStrokesExecute`,
  `setAllHeights/Widths`) only changes loaded pages and isn't undoable.

---

## CI and integrity tests (done 2026-11-29 except CI-04 secrets and CI-08)

Planned with the project owner 2026-11-27 (D17–D20). Replaces P6-05. Workflows live in
`.github/workflows/`: `checks.yml` (every branch and PR) and `build.yml` (`master`, `v*` tags,
manual), `ios.yml` (manual only, CI-08).

### CI

- [x] **CI-01** `checks.yml` on every push and PR: `flutter analyze`, `flutter test`, `cargo test`
  (`rust/`), and a check that the committed `flutter_rust_bridge` output (`lib/src/rust/`,
  `rust/src/frb_generated.rs`) matches what codegen produces. `flutter test` doesn't build the
  Rust library (no test calls `RustLib.init`); if that changes, the job has to build it first.
  *(Changed with T-02: the `flutter` job now installs Rust and runs `cargo build --release` in
  `rust/` before `flutter test`.)*
  `FLUTTER_VERSION` pinned to `3.47.6` (local version, 2026-11-28; `3.50.1` since FU-01).
  `flutter analyze` runs with `--no-fatal-infos`: warnings and errors fail the job, infos don't (the deprecations left on
  purpose in P2-01 are infos). The 8 remaining warnings and the leftover `Color.value` uses were
  fixed. First green run on GitHub 2026-11-28 (commit `cf1d3ea`, push and PR #1).
- [x] **CI-02** Ruleset on `master` (D19): PR required, the `checks` jobs must pass, no bypass,
  no required approvals. Turn on after `update/rework` is merged through a PR with green checks.
  Done 2026-11-28 (set up by the project owner): required checks `flutter`, `rust`, `codegen`;
  deletions and force pushes blocked. Work happens on branches, merged through PRs.
- [x] **CI-03** `build.yml`: Flutter (pinned, D18) + Java 17 (25 since FU-01) + Rust with Android
  targets (cargokit compiles `rust/` inside the Gradle build) → `flutter build apk --release` → APK as
  workflow artifact. Debug-signed until CI-04. Workflow artifacts expire after 90 days.
  Done 2026-11-28: first APK built on `master` after merging `update/rework` through a PR
  (download: Actions → build → run → Artifacts). A Releases page entry comes with CI-05.
- [~] **CI-04** Release signing in CI (with P6-04): keystore (base64) and passwords as repo
  secrets, the workflow writes `android/key.properties`; `build.gradle.kts` falls back to debug
  signing when the file is missing, so local builds keep working. Switching from debug to release
  signing needs one uninstall on each device (different key).
  Built 2026-11-28, pulled forward because the project owner wants new APKs to install as updates:
  CI's debug key is generated fresh on every runner, so CI APKs could never update each other.
  Secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
  `ANDROID_KEY_PASSWORD`; tag builds fail without them, other builds warn and use the debug key.
  The tag check also requires the build number (`+N`, the versionCode) to be higher than in the
  previous `v*` tag. **Missing:** the project owner creates the keystore and adds the secrets
  (keep a backup of the keystore and passwords: without them no further updates are possible).
- [x] **CI-05** GitHub Release on `v*` tags with the build outputs attached; fail if the tag doesn't
  match `version:` in `pubspec.yaml`.
  Done 2026-11-28 (`build.yml`): on a `v*` tag the `android` job first checks that the tag is
  `v` + the pubspec version without the build number (`v0.1.0` for `0.1.0+2`), then builds; the
  `release` job (only on tags, `contents: write`) creates the GitHub Release with
  `betternotes-<tag>.apk` and generated notes (PRs since the last release). Tags with a `-`
  (`v0.2.0-beta1`) become pre-releases. To release: raise `version:` in `pubspec.yaml` through a
  PR, then tag the merge commit on `master`: `git tag v0.1.0 && git push origin v0.1.0`.
  Signed with the release key (CI-04).
- [x] **CI-06** Linux build (`flutter build linux --release`, GTK/ninja/clang packages, Rust) as
  `.tar.gz`. Open decision: AppImage / Flatpak later.
  Built 2026-11-28 (`linux` job in `build.yml`): Ubuntu 24.04 runner (the archive needs glibc
  2.39+), cargokit builds `rust/` in the CMake build; `betternotes-<ref>-linux-x64.tar.gz` with a
  `betternotes/` folder (run `betternotes/betternotes`). Releases attach it next to the APK (the
  release job now collects all `betternotes-<ref>-<sha>-*` artifacts). `build.yml` also runs on PRs
  that change it, so workflow changes are built before the merge. Done 2026-11-29: green in PR #3
  and on `master`; the CI archive starts on Linux (checked by the project owner). Its slowness in
  large windows is R9-08, not the build.
  Decided with the project owner 2026-11-28: Linux and Windows now; macOS and iOS (CI-08) once the
  app is more finished. Test device for iOS later: iPad 6th gen, iPadOS 17 (its last version; Flutter
  3.47 needs iOS 15; `ios/` was raised from 12.0 to 15.0 in CI-08). Without a Mac: unsigned `.ipa` from
  CI + SideStore with a free Apple ID (7-day signatures), or TestFlight with the paid account.
- [x] **CI-07** Windows build (`flutter build windows`, zip of the release folder). Installer
  (MSIX / Inno Setup) later. **(low)**
  Built 2026-11-29 (`windows` job in `build.yml`, `windows-latest`, bash steps, archive with
  `Compress-Archive`): `betternotes-<ref>-windows-x64.zip` with a `betternotes/` folder (run
  `betternotes\betternotes.exe`), attached to releases. Unsigned: SmartScreen warns on the first
  start. First Windows build of the project; can't be built locally (no Windows machine).
  Done 2026-11-29: green in the PR; tested by the project owner on a ThinkPad E14 Gen 5 (AMD):
  runs, performance good.
- [ ] **CI-08** macOS / iOS. Unsigned macOS builds work on GitHub's macOS runners; iOS needs a paid
  Apple Developer account for signing. **(low, future)**
  Started 2026-11-30 (`ios` job in `build.yml`, `macos-latest`): unsigned
  `betternotes-<ref>-ios-unsigned.ipa` for testing on the iPad, sideloaded from Fedora with a free
  Apple ID (7-day signatures). Artifact `unsigned-ios-*`, not attached to releases. Deployment target
  raised to iOS 15. macOS and signed iOS builds still open.
  2026-11-30: the `ios` job only runs on manual runs (`workflow_dispatch`), skipped on push and PR
  (macOS runners queued for a long time and held up a merge); manual runs have their own
  concurrency group. Later the same day it moved into its own workflow, `ios.yml` (only
  `workflow_dispatch`: Actions → ios → Run workflow), so it runs on its own.

### Integrity tests (gaps in the existing tests)

Already covered: `bnf_repository_test` (round trip, append, compaction, concurrent writes,
corrupted / truncated files, interrupted save), `document_file_test` (strokes and images survive
save → load), `undo_redo_test` (page add/delete, strokes and deletes on unloaded pages, two
documents, history cap).

- [x] **T-01** Random operation sequences with a fixed seed: strokes, erasing, page add / delete /
  move, page navigation (lazy loading and unloading), undo/redo, save, compaction. After every
  save: reload from disk and compare with the in-memory document. The seed is printed on failure
  so a run can be reproduced.
  Done 2026-11-28: `test/random_operations_test.dart`. A reference model (page order + strokes per
  page, snapshot undo with the same history cap) runs alongside; after every operation the
  notifier's page list and loaded pages are compared with it, after every save and every
  close/reopen (which compacts) the file is reopened and every page compared. Operations: add
  stroke, erase, move stroke (selection move), add/delete page, go to page (with and without
  waiting for loading), undo, redo, save, close + reopen. Page *move* is left out: the app has no
  such operation yet. CI runs seeds 1–3 × 150 operations; `BN_SEED`, `BN_SEEDS=<n>`, `BN_OPS`
  for longer runs (40 × 300 passes locally in ~30 s).
  - **Bug found and fixed (data loss):** a page that left the loaded window had its save queued;
    if it came back into the window before that save ran, `DocumentStore.loadPages` read the older
    version from the file, and the next save wrote that version back: the newest strokes on that
    page were gone (scroll away from a page right after drawing and back). `loadPages` now waits
    for queued saves. Without the fix 35 of 40 seeds fail. Regression test:
    `test/document_store_test.dart`.
  - **Fixed 2026-11-28 (decided by the project owner, option A):** undoing an erase or a move put
    the stroke on top of strokes it was under before. `ModifyElementsCommand` now stores the
    positions of removed strokes and images (`removedStrokeIndexes`, `removedImageIndexes`); undo
    inserts them there. The renderers take the drawing order from `page.strokes`
    (`addedStrokePositions` in `page_renderer.dart`): the mesh renderer inserts at those positions
    (`mesh_add_strokes(..., positions)`), Dart tiles re-sort their pieces by page order. Moving a
    selection still brings it to the front. The random test compares stroke order again (38 of 40
    seeds fail without the fix); `undo_redo_test` and `stroke_order_test` cover it directly.
    Checked on the tablet (Xiaomi Pad 6, release build) with both renderers: black stroke under a
    red one, black erased, undo -> black back under red; the order also survives close/reopen.
    Not checked on the device: undo of a selection move (covered by `undo_redo_test`).
- [x] **T-02** The renderer doesn't change document data: points stored after pen-up through the
  mesh path equal the input points (automates the check in R9-04).
  Done 2026-11-28: `test/mesh_pen_up_test.dart`, a widget test with the **real Rust library**
  (decided by the project owner): stylus events through a `PageWidget` with the mesh renderer on;
  a freehand pen stroke and a rectangle (shape tool) must be stored exactly as the widget drew
  them, after the page mesh is on screen (`pendingStrokes` empty), after undo/redo and after
  close/reopen. The widget's own screen → page conversion rounds in the last bits, so only the
  input check uses a tolerance (1e-9 mm); everything after it is compared exactly. Checked that it
  fails when pen-up drops a point. Needs `cargo build --release` in `rust/` (`RustLib.init` loads
  `rust/target/release/libbn_renderer.so`); the CI `flutter` job builds it before `flutter test`.
  Settings and editor setup are test subclasses without config files (loading the settings file
  would reset the mesh switch).
- [x] **T-03** Smoke widget test: the app starts and the file manager lists the files of a temp
  directory.
  Done 2026-11-28: `test/app_smoke_test.dart` runs `loadStartupConfig` (mocked SharedPreferences
  pointing at a temp home) and `MyApp` with the same override as `main()`, then expects two
  `.bnf` files and a folder in the list. No Rust needed.

---

## Phase 5: Renderer (GPU meshes)

> **Rewritten 2026-11-26** after all points in `docs/renderer-design.md` §4 were decided (D15, D16).
> The design, the benchmark results and the reasons are in that file; read it (and its "What not to
> do again") before working on this phase. The old tile plan (R1-05, R2-xx, R6-xx) is dropped; the
> texture and native-canvas spike code is archived on the local branch `spike/r1-06`.

Goal (unchanged): fix the old renderer's problems: slow page rendering, the visible switch from the
live stroke to the finished stroke, bad anti-aliasing, and correctness that depends on workarounds
around Flutter's async timing.

### Design (summary, details in `docs/renderer-design.md` §4)

- **Strokes are GPU triangle meshes** drawn by Flutter with `Canvas.drawVertices` and the current
  transform every frame (D15). Sharp at every zoom; no tiles, zoom levels or async frames for ink.
  Antialiasing on Android by Impeller's MSAA (plain meshes, no vertex colours, `srcOver`).
- **Canvas inside Flutter**, no native surface. Zoom and scroll stay with `CustomInteractiveViewer`
  (0.2–16 since R8-03; absolute scale, 1 = 1 logical px per mm); each page paints its meshes in its own widget.
- **Geometry in Rust:** Catmull-Rom smoothing, round joins and caps, dotted strokes, packed into
  chunks (≤ 65k vertices, possibly smaller for cheap eraser updates). Line patterns use the same
  code in a background layer.
- **Data (D4):** Dart owns document, undo and saving; Rust mirrors pages through the existing change
  API and returns meshes (only affected chunks after a change, new strokes in a "recent" chunk).
- **Live stroke:** Rust returns the live mesh per pen event; at pen-up it moves into the page
  unchanged, so pen-up can't change anything. Own motion prediction (about one frame ahead,
  setting to turn it off), never stored.
- **Tools:** everything that is or becomes ink uses meshes; UI markers (eraser cursor, lasso outline,
  handles) may stay Flutter-drawn. Hit testing in Rust with a spatial index, swept eraser, one
  bridge call per eraser event.
- **PDFs (D8):** pdfium in Rust; a base image per page that is never removed, sharper tiles
  (about 1024 px) for zoomed-in areas on top. Ink stays independent.
- **Rollout:** behind a developer switch until every tool works; Android first (D16), Linux built and
  run at every step. The mesh renderer becomes the default; the old Dart renderer is cleaned up
  and stays as a user-selectable fallback (D21).

### Done before the rewrite (Rust tile renderer, removed in R12-02 on 2026-11-26)

- [x] **R0-01** Dispose old `ui.Image`s and `Picture`s in `Tile` (GPU memory leak stopgap).
- [x] **R1-01** `PageRenderer` interface in Dart; old renderer moved behind it.
- [x] **R1-02** Rust crate and `flutter_rust_bridge`, building for Android and Linux.
- [x] **R1-03** Rust page mirror, tile grid, versioning, scheduler, cache, tests.
- [x] **R1-04** Rust tile renderer in the app behind **Settings → Developer → Rust renderer**.
- [-] **R1-05** Exact re-render after zoom (dropped: meshes are always exact).
- [-] **R1-06** Rust tile renderer slow on the tablet (resolved by the redesign: tiles handed to
  Flutter as ~530 images per page were the bottleneck; two spikes failed; see the design doc).
- [-] **R2-01..R2-04** Live stroke overlay / handoff / latency (replaced by R9-03..R9-05).
- [-] **R6-01..R6-03** Native Rust canvas (dropped with D12).
- [-] **R4-01** merged into R10-02; **R4-02** merged into R8-01.

### M1: Measurements (throwaway benchmarks outside the app, gates fixed before running)

- [x] **R7-01** G5: pinch zoom 0.2×↔1× over a document of dense pages on the tablet. Gate: no lost
  frames. If it fails: simplified meshes for small zoom (switched below a pixel), no raster caches.
- [x] **R7-02** G1 again with denser meshes (smoothing + round joins). Gate: no lost frames.
- [x] **R7-03** Bridge cost per pen event (Dart → Rust → live mesh). Gate: fits comfortably in a
  frame at 240 events/s.
- [x] **R7-04** Page-load mesh building time, Dart vs. Rust (number to decide by).
- [x] **R7-05** Eraser call (hit test + hide + chunk re-send) on a dense page. Gate: < 1 ms on the tablet.

**M1 results (2026-11-26, details in `docs/renderer-design.md` §5):** all pass, with these
additions to the plan: R7-01 needs detail levels when zoomed out; R7-02 smoothed geometry plus
**detail levels by zoom** (six levels, 0.4 px tolerance each; switches not visible); R7-03 pen event
p99 0.14 ms in Rust; R7-04 Rust builds a page 4–8× faster than Dart, builds must run off the UI
thread; R7-05 passes with **~8k-vertex chunks**.

### M1.5: First version in the app (2026-11-26, project owner: "it should be in the app to test it")

- [x] **R12-01** Vertical slice behind a new developer switch "Mesh renderer" (old renderer stays the
  default): pages draw finished strokes and line patterns as Rust meshes (one detail level, simple
  chunks, pages outside the screen skipped); active strokes (pen, shapes, lines) drawn as Rust meshes
  with the same geometry; pen-up without a visible change; undo/redo/erase/other changes re-send the
  page's meshes. **Known gaps at first:** no detail levels (zooming out over many dense pages may
  stutter), no prediction, eraser/selection previews may not hide strokes while dragging, laser and
  images as today. The remaining M2–M4 items then improve this step by step.

> **State 2026-11-26: important baseline.** First test by the project owner on the tablet: "runs
> remarkably well". Keep this state working; every later change is measured against it.
> Code: `rust/src/engine/mesh_page.rs` (page mirror, chunks by colour, ≤ 8k vertices),
> `rust/src/api/mesh.rs` (bridge), `lib/features/editor/rendering/mesh_page_renderer.dart`,
> `DrawerWidget` paints the meshes; switch **Settings → Developer → Mesh renderer**.
> `.bnf` files from before commit `5f270c8` no longer open (stroke kind byte; intended, no migration).
> Test document: `flutter test tool/generate_perf_document_test.dart` writes `build/perf_test.bnf`
> (5 pages × 3000 strokes; `BN_PAGES`, `BN_STROKES`, `BN_OUT` change it); import it in the app's file
> manager (e.g. after `adb push build/perf_test.bnf /sdcard/Download/`).

- [x] **R12-02** Clean up, document, remove leftovers from the testing phase before new
  features. Done 2026-11-29. Candidates (check each before deleting):
  - [x] Rust tile renderer removed (2026-11-26, decided by the project owner): `engine/{page,tiles,
    raster,cache,renderer}.rs`, `api/renderer.rs`, its tests and reference images,
    `examples/bench.rs`, and the Dart side (`rust_page_renderer.dart`, `rust_tile_store.dart`,
    `viewport_tracker.dart`, the "Rust renderer" switch). §4.13 still holds for the **Dart**
    renderer (fallback on the other platforms). `tiny-skia` is only a dev dependency now (for
    `examples/mesh_preview.rs`). The R0/R1 notes below describe the removed code (history).
  - [x] `DrawerWidget`/`ActivePainter` (2026-11-29): the tile and erase-preview paths are the
    classic Dart renderer's (the fallback, D21), so they stay; `ActivePainter.paint` is split into
    named steps (tile backgrounds, images, ink, tile ink with erase redraw, active strokes, laser)
    with the drawing order unchanged, and documents which renderer uses what. Removed from `Tile`:
    `addStrokeAsAbstractStroke`, `addBackgroundStrokeAsAbstractStroke`, `checkIfPointsInRect`
    (uncalled) and `extends ChangeNotifier` (unused). Comments that still said "replaced by the
    Rust renderer in Phase 5" fixed.
  - Design doc and roadmap: mark what is history, describe the mesh renderer as it is now.
    - [x] Roadmap: M2–M4 items updated to the current state (2026-11-28).
    - [x] Design doc (2026-11-29): status header, new §0 "The mesh renderer as it is now";
      sections 1–5 marked as history; §4.13 note on D22.

### M2: Rust geometry

- [x] **R8-01** Stroke geometry in Rust (`rust/src/engine/mesh.rs`, tests, preview
  `cargo run --release --example mesh_preview -- out.png`). Smoothing only for freehand strokes:
  `Stroke.kind` (`StrokeKind.freehand` / `shape`, saved in the `.bnf`; shape and line tools and
  line patterns set `shape`); it reaches Rust with the mesh API (R9-02). Why: shapes have few
  points that are corners; a smoothing curve through them would round the corners and bulge past
  the edges. Circles and ellipses are created as freehand (≥ 30 points), so they are smoothed. Dotted lines: the line
  tool's dotted branch is empty today, so there is nothing to render yet.
  Original scope: Catmull-Rom smoothing (fine enough for max zoom), round
  joins and caps, per-point width, dotted strokes; must not rule out a later highlighter technique.
- [~] **R8-03** Detail levels by zoom (R7-02), built 2026-11-28. **No longer a priority
  (project owner, 2026-11-28):** the remaining zoomed-out slowness and the small lag at level
  switches persist, but they can only really be fixed with GPU rendering (e.g. GPU-side geometry /
  levels instead of building meshes on the CPU and copying them to the UI thread). Leave as is;
  don't spend more time tuning this on the CPU path. The tablet check of the coarser overview
  levels is optional. Decided with the project owner:
  - **Max zoom raised from 8 to 16** (`editor_screen.dart`; 12 first, project owner: "it just
    needs a bit more zooming in"). The zoom limits are absolute (1 = 1 logical px per mm), not
    relative to fit width: on the tablet (device pixel ratio 2.5) fit width is ~13.6 device px/mm
    in landscape and ~8.4 in portrait, max zoom 16 = 40 px/mm.
    The old single level (0.004 mm) was meant for 106 px/mm, ~5× finer than needed.
  - **Levels by device px per mm** (zoom × device pixel ratio), five levels, each a factor 2;
    tolerance = 0.4 px at the largest scale the level is used at (never above 0.4 px):
    L0 20–40 px/mm 0.01 mm, L1 10–20 (fit width landscape) 0.02 mm, L2 5–10 (fit width
    portrait) 0.04 mm, L3 2.5–5, L4 below. Table and `level_for` in `mesh_page.rs`.
  - **Coarser overview levels L3/L4, developer setting** (**Settings → Advanced → Coarser
    overview levels**, off by default; applies right away): up to 1 px error instead of 0.4 px
    (L3 0.2 mm, L4 0.4 mm) and no round joins, about half the vertices there. Tried first as the
    default (project owner: zoomed out "the performance still could be better"), but the slowness
    was draw calls (see the measurement below), and the coarse shapes turn small loops into
    polygons. The strip bend now handles reversals (turn ≈ π, no bisector), which round joins
    used to cover. The setting lives in `MeshPages` (not global), Rust drops the overview meshes
    when it changes and Dart refetches the open pages.
  - Live and pending strokes are built at the document's current level (`meshStroke(level)`),
    so pen-up stays invisible.
  - Rust keeps every built level per stroke; a page shows its previous level until the new one
    arrives (finer covers coarser; when zooming in a coarser one shows briefly). After a fetch
    the next finer level is built ahead (`meshPrepareLevel`).
  - The editor reports the level only when it changes (`_updateDetailLevel`), no widget rebuilds.
  - **Hysteresis** (2026-11-28): a level stays while the zoom is within 10 % beyond its range
    (`level_for_current`), so zooming around a boundary doesn't switch back and forth (the
    measurement showed quick 1→0→1, 2→3→2 switches). A level switch still causes a small lag
    while zooming (project owner: "not super noticeable but definitely there"): 3–6 ms per page on
    the UI thread (copying the result, creating `Vertices`) between frames. Options discussed, not
    built (project owner: leave it for now): switch only when the zoom pauses; keep built levels
    in Dart and Rust so switching back is only swapping meshes.
  - Vertices for one dense page (3000 strokes, `cargo run --release --example level_stats`):
    old 587k; L0 433k, L1 288k, L2 230k, L3 172k, L4 145k (−51 % at fit width in landscape;
    with the coarse overview setting L3 105k, L4 80k).
  - Also fixed: a stroke replaced under the same ID while its mesh was being built could keep the
    old mesh (built meshes are now matched by their input, not only by ID).
  - Tests: `levels_follow_the_scale`, `each_level_matches_the_single_stroke_mesh_and_coarser_levels_are_smaller`,
    `prepared_level_is_kept_and_changes_reset_all_levels`.
  - Measurement build (`MeshPageRenderer.measure`, off now; set it to `true` to measure again;
    lines `bn_measure:` in logcat): level switch,
    fetch timings (Rust build / pack, apply on the UI thread) and frames over 8.3 ms. Result: the
    slowness zoomed out was draw calls, not vertices (L4 had the fewest vertices and the slowest
    frames); fixed in R8-02 (merged chunks).
  - Device check (max zoom 12 build): switches not noticeable. Zooming far out could be faster;
    the project owner's main complaint there is a different, older issue (R9-07). Max zoom 16:
    "16 is good". Still to check: the coarser overview levels.
- [~] **R8-02** Chunk packing per page. **Done:** chunks by colour, ≤ 8k vertices (R7-05),
  background layer for line patterns, Rust tests. **Chunks merged across colours (2026-11-28):**
  a stroke joins an earlier chunk of its colour if no stroke in the chunks after it overlaps it
  (bounding boxes), so the picture stays the same as drawing in order (pixel test
  `merged_chunks_draw_the_same_picture_as_strokes_in_order`, fails without the overlap check).
  Found with a measurement build: pages with mixed colours had ~800 chunks (one per colour run),
  i.e. ~2400 draw calls with 3 pages visible; the M1 benchmark had used one colour (5 chunks).
  Tablet, perf test document: 755–841 → 182–226 chunks per page; with 3 pages visible (L4) frames
  over budget 40/s → 6/s, raster p50 12.1 → 8.4 ms (max 32.7 → 13.5 ms); level switches no
  longer cause slow frames. Packing costs 5–14 ms per page on the Rust worker. **Missing:** "recent" chunk for new strokes and
  re-sending only affected chunks; today every change re-sends all chunks of the page.

> **State check 2026-11-28** (code read against these items; R12-01 already covered much of M3 and
> part of M4, so the items below say what is done and what is still missing). `[~]` = partly done.
>
> **How much the gaps matter (2026-11-28):** the project owner finds the renderer "working pretty
> nicely" in normal use. Most open items are about scale and edge cases, not visible faults:
> - Not visible in normal use: R9-03 (whole `PageWidget` rebuilt per pen move) and R8-02 (whole page
>   re-sent per change) are efficiency; they only show on very dense pages or weaker devices.
>   R10-02/R10-03 (hit tests in Dart) only get slow with thousands of strokes per page.
> - Can be visible: R8-03 (zooming far out over several dense pages may stutter; persists, no
>   longer a priority, really fixable only with GPU rendering), R10-04 (laser
>   still drawn by the old Dart path, may look slightly different).
>
> **Open decision:** make the mesh renderer the default sooner (R11-01/R11-02) and treat the rest
> as follow-up improvements. Before deciding: a short check on the tablet with the perf test
> document (dense pages, zoomed out, eraser and selection) to see which items actually have to
> come first.

### M3: Mesh renderer in the app (developer switch)

- [~] **R9-01** Mesh renderer behind a developer switch: pages draw page colour, background
  meshes, images and ink meshes under `CustomInteractiveViewer`. **Done** (R12-01; switch in
  **Settings → Advanced → Mesh renderer (experimental)**, applies to documents opened afterwards;
  replaced by **Settings → Editor → Renderer** in R11-02).
  **Missing:** pages outside the screen still paint: `DocumentWidget` is a `Column` that paints
  every loaded page. Rust only holds the loaded window (current page ± `lazyLoadRange` = 1), so
  this is cheap today, but matters once more pages stay loaded (R9-06) (R7-01).
- [x] **R9-02** API: mesh calls instead of tile parts (`rust/src/api/mesh.rs`): open / close page,
  close document, add strokes (with positions, so undo restores the order), remove strokes, hide
  strokes, set background, fetch page meshes (built on a Rust worker thread), mesh for one stroke.
- [x] **R9-03** Live stroke. **Done:** active strokes (pen, shapes, lines) are drawn with
  `meshStroke`, the same geometry as the page, cached per stroke.
  Done 2026-11-29 (agreed with the project owner first; own branch `r9-03/live-layer`):
  - **Live layer:** `DrawerWidget` paints two layers, each behind a `RepaintBoundary`:
    `PagePainter` (background, images, page ink, the Dart renderer's erase redraw) and
    `LivePainter` (strokes being drawn, pending strokes, moved selection, laser). Pen, shape,
    line and laser moves and the laser fade call `LiveStrokes.changed()` instead of `setState`,
    so the `PageWidget` isn't rebuilt and the page layer isn't repainted per move.
  - **Found on the way:** every pen move used to repaint the whole page (~200 mesh draw calls on
    a dense page, and no repaint boundary in the editor). The page painter returned
    `shouldRepaint` = `false` and only repainted because the selection painter next to it
    always repainted. `PagePainter.shouldRepaint` now compares page, meshes, tiles and their
    version, and erased strokes. `DrawerWidget` watches `PageTiles` with its version, because
    the tile grid is updated in place.
  - **Not done, on purpose:** growing the live mesh per event. Measured on the desktop
    (temporary benchmark), rebuilding from all points costs 0.02 ms at 250 points, 0.12 ms at
    1000 and 0.44–0.73 ms at 3000 (handwriting strokes have 20–60). Growing it would also give up
    the exact pen-up, because the point simplification works on the whole stroke.
  - Eraser and selection moves still rebuild the page widget (the eraser changes the page on
    every move anyway; selection menus need rebuilds). Dead pen-cursor code (`_currentPosition`,
    never set) removed.
  - Test: `pen moves repaint only the live layer` (mesh and classic renderer, in
    `mesh_pen_up_test.dart`): after each move the page widget isn't dirty, the page layer doesn't
    need paint, the live layer does. It fails if the pen move calls `setState` again.
  - Measured on the tablet 2026-11-29 (profile builds with `MeshPageRenderer.measure`, perf test
    document; BN before = `r12-02/cleanup`, BN after = this branch, installed side by side under
    temporary package names). Drawing: frames over 8.3 ms ~6/s → ~1.3/s, Dart work per frame
    (UI thread) p50 2.1 → 0.9 ms; the remaining slow frames are GPU time (raster p50 ~8.5–9 ms:
    Impeller redraws all page meshes every frame, see R8-03). Eraser: ~3.7/s → ~0.7/s (short
    runs).
  - Found during the eraser check, also in BN before: a long erase drag freezes the editor for
    seconds. Not caused by R9-03; fixed in **FX-01**.
- [x] **R9-04** Pen-up. **Done:** the committed stroke stays drawn as an active stroke until its
  page mesh is on screen (same geometry), so pen-up shows no change (checked on the tablet).
  Automated check that stored points equal the input points: T-02 (done).
- [~] **R9-07** Zooming and scrolling feel slow and the momentum (fling) gets lost, with both
  renderers and already before R8-03 (project owner, 2026-11-28). Not analysed yet. Candidates
  from reading the code: page changes while scrolling (`setCurrentPageIndex` loads/unloads pages,
  reads the file, builds meshes; frequent when zoomed out), `_onTransformationChanged` correcting
  and writing back the transform on every move, level changes refetching all loaded pages.
  First step: a measurement build that logs dropped frames (duration), page loads and level
  changes with timestamps while the project owner zooms and scrolls; decide the fix from that.
  **Measurement build (2026-11-29, branch `r9-07/measure`):** `lib/core/utils/perf_log.dart`, on
  only with `--dart-define=BN_MEASURE=true` (also switches on `MeshPageRenderer.measure`). Logs
  `bn_measure:` lines: gesture start / end with velocity, fling start / end and flings interrupted
  by a new gesture; frames over budget and gaps between frames while a gesture or fling runs; a
  summary per second (frames, widget builds, page / live paints, transform callbacks); page window
  changes, page load (read / decode on the UI isolate) and save (encode / write) times; level
  changes and mesh fetches. Seen while reading the code, to be confirmed by the measurement: page
  decode and encode run on the UI isolate; the editor rebuilds 200 ms after every zoom (`_isZooming`
  `setState`) and on every page change (`ref.watch` of `currentPageIndex`); a pan fling ends one
  step short (the inertia listener skips the last value because the controller is already
  stopped); a fling after a pinch only continues the zoom, never the pan.
  **Measured on the tablet (2026-11-29, perf test document, fit width):** each page change during
  a fling cost 100–200 ms on the UI thread, in gaps of 25–108 ms (up to 12 frames missed):
  encoding the page leaving the window although unchanged 19–46 ms, freeing its Rust meshes
  11–21 ms (inside the page map lock), decoding the new page 8–35 ms, converting its strokes for
  the bridge (`_strokeData`) 20–50 ms, `meshOpenPage` 4–14 ms. Agreed fixes, one at a time, each
  measured again:
  1. Pages identical to the version in the file (same object, D1) are not encoded
     (`DocumentStore._stored`; test `a page restored to an older object after a save is written
     again`). Encode 19–46 → 0 ms.
  2. Closed pages are freed on a background thread outside the lock (`free_later` in
     `mesh_page.rs`; test `closing_removes_only_the_closed_pages`). 11–21 → 0.5 ms.
  3. Pages are decoded in a background isolate (`compute` in `decodePages`); images are added
     afterwards on the UI isolate (`PageModel.decodeWithoutImages` / `withImages`, images need it
     for decoding). Frozen strokes keep their points as one `Float32List`
     (`Stroke.meshPoints`), built during decoding, which the renderer sends to Rust as is
     (tests `mesh points match the stroke points after decoding`, `mesh points of a stroke being
     drawn follow its points`). Conversion 20–50 → 0.5 ms; decoding no longer on the UI thread.
  Result: page changes miss 1–2 frames (16–25 ms) instead of 5–12; project owner: "the lag spike
  is pretty much gone", good enough. **Still open, not needed now:** the frame build at a page
  switch (11–16 ms, probably building the new page widgets; needs a timeline first);
  `meshOpenPage` (4–8 ms); flings are short (5000 px/s travels ~450 px in ~0.4 s; friction and curve from
  Flutter's `InteractiveViewer`), and the fling after a pinch and the skipped last step above.
  **Tried and dropped (2026-11-29): strokes as flat lists over the bridge** (one `MeshStrokes`
  with ids, colours, smooth flags, point counts and all points instead of one `MeshStroke` per
  stroke). Measured on the tablet per page open: building the lists in Dart 0.9 → 3.8 ms,
  `meshOpenPage` 5.7 → 2.6 ms, total 6.6 → 6.4 ms, no gain; the project owner found it felt worse.
  Building the flat lists (one more copy of all points) costs what the transfer saves, and part of
  `meshOpenPage` is Rust converting the points into its own structs (a desktop benchmark of
  `open_page` alone, 0.02 ms, had left that out). Don't propose it again (e.g. for R10-02) without
  first benchmarking the whole call including the Dart side.
- [ ] **R9-08** **(high)** Linux: the editor is slow in large windows (project owner, 2026-11-28:
  "everything in the editor", drawing most; mouse input). **Measured, not caused by BetterNotes:**
  temporary measurement build (input events, widget builds, paint time, frame timings; removed
  again, project owner) on the RTX 2080 Super, 4K monitor at 120 Hz, KDE Wayland, scaling 1.5: per input
  event ~15 µs, per frame build ~1–2 ms + raster ~2–4 ms with **both** renderers, yet only 20–45
  frames per second reach the screen. A minimal Flutter app that only animates a dot shows the same
  (0.4 ms work per frame): logical window 640×360 → 1600×900: 60 fps, 1920×1080: 30 fps,
  2300×1300 and maximized: 20 fps. Steps of 60/30/20 = presenting a frame takes longer than one or
  two refresh intervals once the window gets large. GTK3 can't do fractional scaling: Flutter sees
  device pixel ratio 2.0 at scaling 1.5 (a maximized window is 5120×2692 physical px, KWin scales it
  down). Same 20 fps with `GDK_BACKEND=x11` (scale 1, 3840×2049), `GDK_GL=gles` and
  `__GL_SYNC_TO_VBLANK=0`. So the limit is in Flutter's Linux embedder (GTK compositor path), not in
  the app. Flutter's `fl_compositor_opengl.cc` treats NVIDIA as "blit unsupported" (flutter#152099,
  #189476, Aug 2026) and has a CPU readback path (`glReadPixels` + `gdk_cairo_draw_from_gl`) for
  non-shareable contexts; which path runs here is not confirmed (no `perf` installed; `gdb`
  samples were inconclusive). The R9-03 cost (paint grows with stroke length, ~0.8 ms at 1000
  points) is real but minor here.
  On Wayland 3.47.6 hands frames over via EGLImage (`shareable`), then GTK3 draws them with
  `gdk_cairo_draw_from_gl`; the CPU readback is only used on X11.
  **Flutter 3.50 (stable 3.50.1)** adds a Wayland subsurface renderer that bypasses GTK
  (flutter#191389, used automatically on Wayland; checked: it creates a `wl_subsurface`). Same test
  app built with 3.50.1, 4K monitor: maximized 20 → 30–33 fps, 1920×1080 logical 30 → 35–39 fps.
  Better, not solved. Both versions stay at 60 fps even in a small window on the 120 Hz monitor,
  while a native GL app (`es2gears_wayland -fullscreen`) runs at 120 fps: Flutter on Linux has a
  60 fps cap here too.
  Decided 2026-11-29 (project owner): update to Flutter 3.50.1 (FU-01). Workaround until then and
  after: a smaller (not maximized) window, or display scaling 2.0 instead of 1.5. Still open:
  report the 60 fps cap and the large-window slowdown to Flutter (test app as reproduction).
- [~] **R9-09** Linux: the whole app (menus too) is slow on weaker hardware (project owner,
  2026-11-29: ThinkPad Yoga 260, Intel HD 520 with Mesa, Fedora 45, KDE Wayland; Stylus Labs
  Write runs fine there; Windows on a ThinkPad E14 Gen 5 with AMD is fine). Findings:
  - **Renderer is not the cause:** a test switch for Skia instead of Impeller
    (`fl_dart_project_set_enable_impeller`) made no difference; `FLUTTER_LINUX_RENDERER=software`
    crashes. Switch removed again.
  - **Fractional scaling:** at 120 % GTK3 renders at scale 2 (logical 1600×900 → 3200×1800 px, 2.8×
    the display's pixels). Minimal Flutter test app: ~30 fps at 120 %, 60 fps at 100 %. Same
    mechanism as R9-08. Workaround: integer scaling (100 % / 200 %).
  - **Full screen at 100 %:** minimal test app maximized (1920×988) 52–60 fps (visible stutter,
    project owner); BetterNotes maximized while drawing only 11–23 frames per second, although a
    frame costs ~1.5 ms build + ~5–7 ms raster. Idle CPU 0 %. The startup warning
    `Timed out waiting for subsurface frame of size …` is Flutter waiting for the first frame of a
    new window size; harmless once at startup.
  - **Low pen rate (cause open):** BetterNotes receives only 12–38 stylus events per second (touch:
    52–74), and each one triggers a frame, so few events mean few frames. Suspected GTK event
    compression; **fix merged anyway (2026-11-29):** `linux/runner/my_application.cc` turns
    compression off for the window and the `FlView` (`gdk_window_set_event_compression`); both
    report it off. The project owner found drawing better with it, but the measured pen rate did
    not rise (13–32 per second after), so the real limit is elsewhere: hardware / libinput, Flutter's
    Linux input handling, or BetterNotes. **Update 2026-11-29 (measured on the Yoga, see below):**
    hardware, libinput and KWin are ruled out (~200 pen events/s reach the process), and GTK event
    compression is confirmed as a real cause; the 13–32 measurement after the fix is unexplained
    (unclear which build it used).
  - **Measured on the Yoga (2026-11-29)**, CI build from PR #5 (Flutter 3.50.1, built *without* the
    event compression fix), maximized at 100 %, `WAYLAND_DEBUG=client` + `top -H`:
    - **Baseline:** native GL (`es2gears_wayland -fullscreen`, 1920×1080) runs at a steady 60 fps.
      KWin and the Mesa/i915 driver can present full-screen frames at the refresh rate.
    - **Pen input:** KWin delivers ~200 `zwp_tablet_tool_v2.motion` events per second to the process
      while drawing, so the loss happens inside the process.
    - **GTK event compression confirmed:** a plain GTK3 test (PyGObject, pen motion counter,
      artificial 35 ms per frame, ~14 fps) gets ~14 pen events/s with compression on (one per frame)
      and ~200/s with it off on the toplevel `GdkWindow`. The runner fix above is therefore correct
      for GTK. Still to check with a build from master: does Flutter then see ~200/s? If not, the
      loss is in Flutter's Linux pointer handling.
    - **Full-window software repaint per frame (main cause of slow frames):** each Flutter frame
      (EGL subsurface `wl_surface.commit`) is paired with a commit of GTK's toplevel surface that
      uses a *new* `wl_shm` buffer of 1920×1036 (~8 MB; 516 `create_pool` for 600 commits), damage
      `(0, 48, 1920, 988)` = the whole Flutter area, plus `set_min_size` / `set_max_size` /
      `set_window_geometry` each time. Source: Flutter 3.50.1 `fl_view_renderer_subsurface.cc`
      presents the frame, then `g_idle_add(redraw_cb)` → `gtk_widget_queue_draw()`; the subsurface is
      synchronized, so the parent must commit to show the frame, and GTK3 on Wayland repaints the
      damaged area into a CPU (shm) buffer, which KWin then uploads as a texture. At 20–30 fps that
      is ~200 MB/s of CPU drawing + uploads on a dual-core i5-6300U sharing memory bandwidth with the
      HD 520. Every frame pays it (menus, scrolling, drawing), and it grows with window area,
      which also explains R9-08. While drawing: 20–30 frames/s, main thread ~50–60 % of a core
      (GTK, Dart UI and the repaint run on it in sequence).
    - Pen rate and frame rate amplify each other: with compression on, slow frames mean fewer pen
      events, which mean fewer frames.
    - Tools kept in the session scratchpad (rebuild if gone): `pen_gtk3.py` (GTK3 pen rate test),
      `timeline.py` (per-second pen/touch/pointer events and commits from a `WAYLAND_DEBUG` log).
  - **Monitor change bug (Flutter 3.50):** after moving the window from the 4K monitor (scale 2) to
    the second monitor (scale 1) the content fills only the top left quarter, the rest is black.
    Reproduced on the desktop with and without the event fix (KWin script + screenshots). Cause:
    the subsurface renderer sets `wl_surface_set_buffer_scale` only when the subsurface is created
    (`fl_subsurface_egl.cc`). Workaround: start the app on the monitor it is used on. Not worked
    around in our runner (would mean recreating Flutter's internal view).
  - **Decided 2026-11-29 (project owner):** Linux stays as it is for now. **Next, later:** set up the
    project on the Yoga and measure there: raw pen rate (`sudo libinput debug-events`), a minimal
    Flutter pen test app (counts events, draws a red dot per point; source kept in the session
    scratchpad, rebuild if gone), DevTools. Flutter bug reports still to write: fractional scaling
    rendered at ceil(scale); buffer scale not updated on monitor change; frame rate in large
    windows and the 60 fps cap on 120 Hz; **subsurface renderer forces a full GTK software repaint
    + new shm buffer of the parent surface per frame** (evidence: the Wayland log above; fix
    idea: commit the parent without redrawing, or desynchronized subsurface; draft:
    `docs/flutter-issue-subsurface-repaint.md`, not filed yet). Raw pen rate and
    the GTK side are done (see measurements above). **Next:** rerun the `WAYLAND_DEBUG`
    measurement with a build from master (event fix included) and count the pen events Flutter
    receives. Workaround until Flutter fixes the repaint: a smaller window instead of maximized.

- [ ] **R9-05** Motion prediction (own, about one frame ahead) with a setting to turn it off.
  In-app pen-event-to-frame timing as regression check against the Dart renderer.
- [~] **R9-06** Undo/redo. **Done:** undo/redo goes through the change API (add / remove strokes,
  positions restored, 2026-11-28). **Missing:** recently seen pages keep their meshes after they
  leave the loaded window (memory limit); today a page's meshes are dropped when it is hidden and
  rebuilt when it comes back.

### M4: Tools on the mesh renderer (one item each; the mesh renderer became the default before all are done, D22)

- [x] **R10-01** Shapes and lines: live mesh while dragging, moved into the page at release
  (R12-01).
- [~] **R10-02** Eraser. **Done:** strokes hit while dragging are hidden in Rust
  (`meshSetHidden`), the erase is one `modifyElements` at pen-up.
  **Partial eraser (2026-11-29, branch `r10-02/partial-eraser`, agreed with the project owner
  first):** **Erase: Whole stroke / Partial** in the eraser menu, per eraser tool. Cutting happens
  in Dart on the stored points (`lib/features/editor/editing/partial_erase.dart`; the eraser
  feels fine, so no Rust hit test for now): points inside the eraser are dropped, a new end point
  (width interpolated) is inserted where a segment crosses the eraser radius plus half the stroke
  width, so the round cap ends at the eraser's edge; long segments (shapes, lines) are split;
  pieces shorter than their width are dropped; pieces get new IDs and are smoothed again from their
  own points (the curve right at a cut can move slightly). While dragging, cut strokes are hidden
  and their pieces drawn in the live layer (and cut again); at pen-up one undo step replaces each
  cut stroke by its pieces **at its place in the stroke order** (`modifyElements` and
  `ModifyElementsCommand` take insert positions for added strokes, redo uses them). Images are
  erased as with the whole-stroke eraser (when the eraser touches an image's edge; project owner).
  Both erasers now cover the path between two pointer events in steps of half the radius, so a fast
  move can't skip strokes. Saving the eraser menu no longer resets the tool's shape and ID. Tests:
  `partial_erase_test.dart` (geometry), `eraser_test.dart` (drag over lines, order, undo / redo;
  the FX-01 reference now uses the steps), `random_operations_test.dart` (cuts with undo / redo /
  save / reload). Partial eraser checked on the tablet by the project owner 2026-11-29. **Still open (not needed now, project owner:
  the eraser feels good):** hit test in Rust (spatial index, one bridge call per event),
  re-sending only changed chunks.
- [x] **FX-01** **(high)** Eraser freezes the editor during a long drag, worse the more strokes are
  erased without lifting (project owner, 2026-11-29; both renderers, also before R9-03).
  Measured with a VM timeline from the tablet (perf test document): the time to handle one
  eraser pointer event grows from 0.2 ms to 5 ms over a 5 s drag; at ~220 events/s the UI thread
  is 97–98 % busy after ~2.5 s and draws no frames for ~3 s. GC runs concurrently and doesn't
  block it; frame build/paint stay at 1–3 ms. Cause in `_pointerMove` (eraser branch): each event
  checks all ~3000 page strokes with `erasedStrokes.contains` (a list scan that grows with every
  erased stroke) before the hit test, and the hit test walks every point of every stroke for its
  bounding box. Fix agreed with the project owner: a set of erased stroke IDs, and a cheap
  bounding-box rejection before the point-level test. The full Rust hit test stays R10-02.
  Done 2026-11-29 (branch `fix/eraser-lag`): `alreadyErased` ID set per event, bounding boxes
  cached per frozen stroke (`_eraserBounds`, an `Expando`). Test `eraser_test.dart`: one long
  drag over 300 strokes erases after every event exactly the strokes the previous hit test did,
  and the page afterwards lacks exactly those. Checked on the tablet by the project owner
  ("the fix works", profile build with the perf test document).
- [~] **R10-03** Lasso/rect selection. **Done:** selected strokes are hidden in the page mesh
  while moving and drawn as active strokes.
  **2026-11-29 (branch `r10-03/selection`, agreed with the project owner first):**
  - **Move and rotate through a matrix:** the live layer draws the selected strokes with one
    transform (`LiveSelection`), so their meshes are reused while dragging and the page widget isn't
    rebuilt per move (the outline repaints through the live layer's notifier); the points are
    transformed at pen-up (exact: smoothing doesn't change under moves and rotations). **Scaling**
    stays exact (points per move, option a): a stretched transform would also stretch line widths.
  - **Images move live** (was in `NEEDS_FIX.txt`): the page leaves selected images out
    (`PagePainter.hiddenImageIDs`), the live layer draws them where they are moved (above the
    page ink while dragging).
  - **Lasso hit test stays in Dart** (once per lasso; `lib/features/editor/editing/lasso.dart`):
    "touches" also counts segments coming closer to a lasso edge than half the line width (long
    shape edges, lines); "inside" rejects segments leaving a concave lasso.
  - **Highlight:** a wider copy of each selected stroke in the selection colour under it (one
    layer, no overlap darkening), hidden while scaling; **Settings → Editor → Highlight selected
    strokes** (on by default).
  - **Colours per selection tool:** area (fill, outline, highlight; default blue) and controls
    (handles, rotate handle, menu and its buttons; default red), set in the tool's menu. The
    editor setup's `selectionColor` is no longer used. Saving the selection menu no longer resets
    the tool's ID. The selection menu's colour button is drawn in the colour it applies
    (the current pen colour; project owner).
  - **Side handles** (project owner): dots in the middle of each edge scale along one axis of the
    selection rectangle only (left / right along its width, top / bottom along its height, also
    after a rotation); like the corners, strokes keep their per-point widths. Corners still scale
    freely.
  - A drag no longer loses its first step.
  - Tests: `lasso_test.dart`, `selection_test.dart` (lasso, drag without rebuild, exact points,
    image live, stored; colours; side handle scales one axis).
  - Measured: BN after (profile, perf test document, large selection dragged / rotated / scaled):
    21 % of frames over budget, longest build 78 ms; the BN before log was not captured, so no
    measured comparison. Project owner: "works and feels much faster".
  **Still open (not needed now):** hit test in Rust; the lasso rule is one setting for all
  selection tools (`EditorSetup.selectionMode`), although the tool has its own field
  (`SelectionTool.selectionRule`, also read from a misspelled JSON key).
  Checked on the tablet by the project owner 2026-11-29 (moving, rotating, scaling, side handles,
  images, colours, highlight).
- [x] **R10-04** Laser on the mesh renderer. Done 2026-11-29 (branch `r10-04/laser-mesh`, agreed
  with the project owner first): laser strokes are drawn with `meshStroke` like the pen (classic
  renderer: Dart path, D21), coloured stroke plus a white core of half the width. Fade (option
  a2): a fading stroke is drawn opaque into a layer of its opacity and the core into a nested layer
  that is gone halfway through the fade, so overlapping triangles never darken and the stroke turns
  fully into its colour before it disappears (the project owner liked that effect of the old
  path, without its overlap circles). The fade is computed per frame from the time (`LaserTrail`,
  `laser_trail.dart`) instead of 100 ms steps; same timing as before. Also, per laser tool: its
  own colour (existing colour picker, shown on the tool icon) and an end mode (`LaserEnd`): fade
  out, trail (each point vanishes the set time after it was drawn, already while drawing; the pen
  position stays while the pen is down) or disappear at pen-up (the old fade-out switch off; old
  settings are mapped). Saving the laser menu no longer resets the tool's colour and ID. Test
  `laser_trail_test.dart`. Checked on the tablet by the project owner. The frame-time gate against
  the Dart laser was skipped by the project owner (it looked good); the trail mode rebuilds the
  laser mesh every frame while it shrinks (same cost as a pen move), not measured.
- [x] **R10-05** Images: drawn between background and ink, so all ink lies on top of images. This is
  the intended order (project owner, 2026-11-28) and the same as in the Dart renderer; no
  per-element layer order. Eraser cursor and lasso outline stay Flutter UI (already the case).

### M5: Default (mesh is the default on all platforms since 2026-11-29, D22)

- [ ] **R11-01** Full check on the tablet and on Linux (all tools, no-go list from the design doc
  §4.1). *(Changed 2026-11-29, D22: the mesh renderer is already the default on all platforms;
  this check now finds what has to be fixed rather than gating the default.)*
- [x] **R11-02** Renderer choice becomes a normal setting (**Settings → Renderer**: "Mesh"
  (default) / "Classic (fallback)") instead of the developer switch. Manual only, no automatic
  switching (D21). Changing it doesn't touch the document data.
  Done 2026-11-29 (D22): **Settings → Editor → Renderer** (segmented button, hint "applies to
  documents opened afterwards"); `Settings.renderer` (`RendererChoice.mesh` / `classic`), stored
  as `renderer` in the settings file; a missing or unknown value means mesh, the old
  `meshRenderer` key is ignored and removed on the next change. `meshRendererEnabledProvider`
  defaults to `true`; `random_operations_test` and `undo_redo_test` set it to `false` (document
  data only, no Rust library needed). Developer switch removed.
- [ ] **R11-03** Clean up the old Dart renderer as a maintained fallback (D21): remove testing
  leftovers and dead paths, keep it fully behind the `PageRenderer` interface, document what it
  supports (current tools) and what it doesn't (mesh-only features), and make mesh-only features
  degrade gracefully there instead of failing. Integrity tests (T-01..T-03) run against document
  data and stay renderer-independent.

### M6: PDFs (right after the stroke renderer)

Built 2026-12-02 on branch `feature/reopen-position` (project owner: "lets introduce the proper pdf
import"). Checked on the tablet: `systh_teil_1.pdf` (369 pages, 22.6 MB) imports in ~2 s (before:
every page rendered at import), opens and scrolls with the pages rendered by pdfium. Zoom detail
still to check by the project owner. Tests: `pdf_import_test.dart` (real pdfium: import, sizes,
pixels, compaction, password), `pdf_import_banner_test.dart`, Rust `engine::pdf` tests.

- [~] **R3-01** Embedded PDF blocks in `.bnf` v2 (`pdf` entry type, streamed in from the file).
  Pages store a PDF background `(pdfBlockID, pageIndex)`; background kind byte: none / image /
  PDF page. Page blocks list the PDF block with their image blocks, so compaction on close drops
  a PDF no page uses (`docs/bnf-format.md`).
- [~] **R3-02** Page size from pdfium's page size (after `/Rotate` and crop box), in mm. pdfium's
  `FPDF_RenderPageBitmap` applies rotation and crop box when drawing.
- [~] **R3-03** pdfium in Rust on a dedicated thread (`rust/src/engine/pdf.rs`), reading the PDF
  block by byte range from the `.bnf` (custom file access). Per page a base picture at fit-width
  resolution, plus one detail picture of the visible part at screen resolution once zoomed in
  >1.2× beyond it (rendered 150 ms after zoom/scroll rests). Simpler than the planned ~1024 px tile
  grid; tiles only if the detail render turns out too slow on the tablet. Gate still to check on
  the tablet (no blank areas, sharp shortly after zoom ends, no lost frames while pinching).
  Shipped binaries: Android arm64/arm/x64 (`jniLibs`), Linux x64 and Windows x64 (bundle), iOS
  and macOS see R3-10. APK +18 MB.
- [~] **R3-04** Import is instant: page count and sizes only, the PDF copied as is, the note
  written under a temporary name and renamed when complete. The banner shows a running import
  without page progress.
- [~] **R3-05** Password-protected PDFs: the banner asks for the password (again if wrong); the
  note stores the PDF without encryption (pdfium `FPDF_SaveAsCopy` with `FPDF_REMOVE_SECURITY`),
  so it opens without asking (decided 2026-12-02, recommended in the discussion before).
- [~] **R3-06** `pdfx` removed. The developer setting "PDF import resolution" came back with R3-11.
- [~] **R3-09** Licenses of the shipped pdfium (2026-12-02): pdfium is BSD-3-Clause and contains
  libraries under permissive licenses only (MIT, BSD, Apache-2.0, zlib, libpng, Boost, Unicode v3,
  FreeType License chosen over GPLv2), all MIT-compatible. Their texts are committed in
  `assets/licenses/pdfium/` (refreshed by `tool/fetch_pdfium.sh`) and shown on the license page
  (`core/utils/native_licenses.dart`); FreeType's credit line is in the README and on its entry.
  Still open: notices of the Rust crates compiled into `fn_renderer` (MIT/Apache/ISC, e.g.
  i_overlay, i_triangle, libloading) are not on the license page yet.
- [~] **R3-10** pdfium on iOS and macOS (2026-12-02, project owner chose bundling over a `pdfx`
  fallback): `tool/fetch_pdfium.sh ios|macos` (on macOS) builds `pdfium.xcframework` (device +
  simulator arm64/x64) and a `pdfium.framework` from the macOS library into
  `rust_builder/{ios,macos}/Frameworks/`; the `fn_renderer` pod embeds them
  (`vendored_frameworks`), Dart loads them from the app's `Frameworks` folder. pdfium's binaries
  need **iOS 17 / macOS 13**, so the app's minimums were raised (from iOS 15 / macOS 10.14).
  `ios.yml` fetches pdfium and checks the framework is in the app. **Not built yet**: no Mac
  here; run `ios.yml` and check PDF import on a device. macOS has no CI.
- [~] **R3-11** Developer setting "Import PDFs as images (old import)" (project owner
  2026-12-02, for comparison): each page rendered once by pdfium into a JPEG (quality 100, like
  pdfx did) at the "PDF import resolution" (2–6 px per point, ≤ 8192 px side), stored as the
  page's background image; no PDF in the note. Pages written one by one with progress in the
  banner. JPEG encoding: `jpeg-encoder` crate (MIT/Apache + IJG; IJG credit in README and license
  page). Test: `pdf_import_test.dart`.
- [ ] **R3-07** Text selection, links and search in PDFs via pdfium's text API (from "Later").
- [ ] **R3-08** Fonts not embedded in a PDF: pdfium only finds system fonts on desktop Linux;
  check Android with such a PDF.

### M7: Other platforms

- [ ] **R5-01** Build and test on Windows, macOS, iOS, incl. whether mesh edges are smoothed.
  *(Mesh is already the default there since 2026-11-29, D22; Windows needs a check with a CI zip
  from after that change.)* **(low)**
- [ ] **R5-02** Web via WASM (threads need cross-origin isolation headers). **(low)**
- [-] **R5-03** Delete the old Dart renderer (dropped 2026-11-27: it stays as a fallback, D21;
  cleanup in R11-03).

### Later / optional

- Linux edge smoothing (options in `docs/renderer-design.md` §4.5: textured AA on Linux only, a
  cheaper textured AA, or MSAA in Flutter's Linux embedder).
- Highlighter (choose and measure the transparency technique first, design doc §4.6).
- Partial eraser (cut strokes where the eraser passes).
- Lossless PDF export: copy the original PDF pages and draw strokes on top as vectors.
- Move `.bnf` reading/writing into Rust (Rust already holds page data).

### Notes on the done items (tile renderer, R0/R1)

- R0-01: `Tile` disposes the image it replaces and every `Picture` after `toImage`.
  `PageTilesNotifier.set/remove` dispose the images of replaced/dropped grids (`disposeTileGrid`);
  grids finished for pages that were hidden meanwhile are disposed too. Safe because the state
  change rebuilds the painters before the next frame, and recorded pictures keep their own reference.
- R1-01: `rendering/page_renderer.dart` defines `PageRenderer` (`showPage`, `hidePages`,
  `closeDocument`, `updateStrokes`, `updateBackground`, `resizePage`) and `pageRendererProvider`.
  Every call passes the page after the change; the renderer keeps the latest version per page and
  re-renders if it changed during a render (this replaced the `identical(current, page)` check
  against the notifier state). `rendering/dart_page_renderer.dart` wraps the old code
  (`TileRenderer` pool, `pageTilesProvider`). `DocumentNotifier` and `OpenDocumentsNotifier` no
  longer know about tiles. Still reading `pageTilesProvider` directly: `DrawerWidget` (paints the
  tiles, eraser preview uses `Tile.aStrokes`) and `PageWidget` (placeholder until rendered); both
  go behind the `TileLayer` widget in R1-04.
- R1-02: Rust crate `bn_renderer` in `rust/` (API in `rust/src/api/`), cargokit glue in
  `rust_builder/` (a local Flutter plugin, path dependency in `pubspec.yaml`), generated Dart
  bindings in `lib/src/rust/` (`flutter_rust_bridge.yaml`). `main()` calls `RustLib.init()` and prints
  the crate version. For now the API only has `renderer_version()`.
  - Toolchain: rustup in `~/.cargo` (stable), Android targets aarch64/armv7/x86_64/i686,
    `flutter_rust_bridge_codegen` 2.13.0 (must match the `flutter_rust_bridge` versions in
    `pubspec.yaml` and `rust/Cargo.toml`). `cargo` must be on PATH for `flutter build`/`run`
    (also when started from Android Studio). cargokit builds the crate during the normal Flutter build.
  - After changing `rust/src/api/`: `flutter_rust_bridge_codegen generate`. Rust tests: `cd rust && cargo test`.
  - Set up with `flutter_rust_bridge_codegen integrate --no-dart-fix --no-dart-format
    --no-integration-test --rust-crate-name bn_renderer --rust-crate-dir rust`. Without the
    `--no-dart-*` flags it reformats the whole codebase; it also replaces `main.dart` with a demo
    (restored by hand).
  - Verified: Linux debug build runs, Android debug APK (arm64, armv7, x86_64 libs) runs on the tablet.
    Not tried: release builds.
- R1-03: `rust/src/engine/` (no Flutter dependency, not exported to Dart yet):
  - `page.rs`: `PageMirror` per `PageKey (doc, page)`, layers `Background` (page colour + line
    pattern) and `Ink`. Changes are deltas (`add_strokes` replaces same IDs like
    `modifyElementsExecute`, `remove_strokes`, `set_background`, `resize`). Versions: one global
    counter; each change bumps the cells of an 8 mm `VersionGrid` that its area touches. A tile's
    version = max of its cells, so versions are zoom-independent.
  - `tiles.rs`: 256 px tiles; `Scale` = device px per mm (exact f32 as key); levels 2^n px/mm.
  - `raster.rs`: tiny-skia, same stroke look as `draw_strokes.dart` with two fixes: constant-width
    strokes are one path (no darker spots with transparency), and the varying-width outline reaches
    the end points (the Dart outline stopped mid-segment, a visible gap before the end cap).
    Tiles are rendered with **16 px padding** and cropped: tiny-skia anti-aliases clipped paths
    differently, which gave seams (up to 55/255) at tile borders. Output: straight-alpha RGBA.
  - `renderer.rs`: own worker threads (not rayon: the scheduler needs "pick the most important
    wanted tile" with cancellation, simpler with a mutex + condvar). `set_viewport` replaces the
    set of wanted tiles (visible, then a prefetch ring); dropping a tile from it is the
    cancellation. Renders whose page changed meanwhile are dropped and redone. Delivered versions
    are tracked; Dart calls `forget_tiles` when it evicts. Rust-side `LruCache` (64 MB default).
    Events may arrive out of order: the receiver keeps the highest version.
  - Tests (`cd rust && cargo test`): 29 (unit, renderer behaviour incl. cancellation with a
    blocked sink, reference PNGs in `rust/tests/reference/`, seam test tiled vs. one pass).
    Update references with `BN_UPDATE_REFERENCE=1 cargo test --test reference_images`, then look
    at them.
  - Benchmark: `cargo run --release --example bench`; on the tablet:
    `cargo ndk -t arm64-v8a build --release --example bench`, push to `/data/local/tmp`.
    Whole A4 page delivered / update after one new stroke:

    | page, 8 px/mm (140 tiles) | Ryzen 5600X, 8 threads | Tablet (SM8250), 7 threads |
    |---|---|---|
    | sample page | 9.8 ms / 1.1 ms | 32.8 ms / 3.3 ms |
    | dense (1000 strokes × 60 points) | 18.9 ms / 3.3 ms | 60.9 ms / 9.6 ms |

    Single thread on the tablet: 0.35 ms per background tile, 0.6–4 ms per ink tile.
  - Strokes are culled per tile by bounding box only (linear scan); a spatial index comes with R4-01.
  - Not in the renderer yet: images (`ImageModel`, still painted by Flutter), eraser preview, laser.
- R1-04: Rust renderer usable in the app behind **Settings → Developer → Rust renderer**
  (`Settings.rustRenderer`, mirrored into `rustRendererEnabledProvider`; read when a document is
  opened, so switching needs a reopen). Default off.
  - API `rust/src/api/renderer.rs`: one renderer per process; all change calls are `sync` (keeps
    them ordered; async calls run on a thread pool). Tiles come through one stream
    (`rendererTileStream`). `rendererReset()` runs first (hot restart); the stream call is async,
    so tiles finished before it are kept and resent (`forget_all`).
  - **Pixels are premultiplied** (`PixelFormat.rgba8888` is documented as premultiplied); the
    straight-alpha conversion from R1-03 was wrong and is gone (tiny-skia's data is sent as is).
  - `rendering/rust_tile_store.dart`: decodes tiles (`decodeImageFromPixels`), keeps the newest
    version, disposes replaced images, LRU budget 96 MB (tiles painted in the last second are
    kept), evicted tiles reported with `rendererForgetTiles`. `waitFor(pending)` completes when
    given tile versions are shown (500 ms timeout).
  - `rendering/viewport_tracker.dart`: after every frame reads each page's real on-screen
    transform (`getTransformTo(null)`), sends visible rect + scale per page. Scale = next power of
    two ≥ zoom × devicePixelRatio (tiles drawn slightly scaled down; exact scale is R1-05).
  - Painting: no separate `TileLayer` widget; `ActivePainter` (`drawer_widget.dart`) paints the Rust
    background layer, then images, then the ink layer, then live strokes (same order as before).
    Missing tiles are filled with the nearest other scale, clipped per tile (never two scales on
    top of each other). The Rust background layer is transparent; `PageWidget` paints the colour.
  - Hidden strokes: strokes being erased or selected (`erasedStrokes` in `page_widget.dart`) are
    hidden in the Rust ink layer (`rendererSetHidden`), Flutter draws the preview.
  - Pen-up handoff (both renderers): `PageRenderer.updateStrokes` completes when the change is
    visible (Rust: the change calls return the visible ink tiles to wait for). `PageWidget` keeps
    committed strokes in `pendingStrokes` (drawn like active strokes) until then. Replaces the
    one-extra-build workaround in `DrawerWidget`.
  - Fixed on the way: committing a selection didn't rebuild `PageWidget`, so `DrawerWidget` kept
    the old `erasedStrokes` (invisible with the Dart renderer, strokes stayed hidden with Rust).
  - Tested on Linux (Xephyr + xdotool, generated sample document): open, zoom in/out, pen
    stroke (no gap at pen-up in burst screenshots; small anti-aliasing difference between the
    vector preview and the tile, R2-02), eraser with preview, undo, lasso select + commit (5/5
    correct; one earlier run left the selected word hidden and could not be reproduced).
    Moving a selection could not be tested with a mouse (needs stylus). Tablet: see R1-06.
  - Seen with the Dart renderer: after selection commits, a word was drawn as large blobs cut at
    tile borders (the Rust renderer draws the same data correctly). Looks like a bug in the old
    tile code; not investigated (R5-03 removes it).

---

## Flutter update

- [x] **FU-01** Update Flutter 3.47.6 → 3.50.1 (for R9-08; planned and decided with the project
  owner 2026-11-29). The local SDK (`~/files/flutter`, git checkout) is switched to the tag
  (no other projects use it; back: `git checkout 3.47.6`). 3.50.1 aborts Android builds with AGP
  < 9.1.1 and Kotlin < 2.4.10 (`DependencyVersionChecker.kt`): AGP 9.0.1 → 9.3.1, Kotlin
  2.3.20 → 2.4.20; Gradle 9.5.0 and Java 17 stay. Dart packages were current except `pdfx`. Dart
  3.10 → 3.14: regenerate the `flutter_rust_bridge` output (formatting may change, CI `codegen`).
  `FLUTTER_VERSION` in both workflows (D18). Check: analyze, all tests, `cargo test`, Linux and
  APK builds, frame rates on Linux, the tablet with both renderers.
  Done locally 2026-11-29: SDK on `stable` = 3.50.1 (Dart 3.14.0); AGP 9.3.1, Kotlin 2.4.20,
  `pdfx` 2.11.1; analyzer: no errors or warnings, infos 49 → 112 (all deprecations, see FU-02);
  41 Flutter tests and 29 Rust tests pass; `flutter_rust_bridge` output unchanged; Linux and APK
  release builds work. **Fix needed:** AGP 9.3 reports the compile SDK as `android-37.0`; the
  vendored cargokit (`rust_builder/cargokit/gradle/plugin.gradle`) parsed `37.0` as an int and the
  APK build failed; it now takes the major level. **CI needs Java 25** (was 17): AGP 9.3's lint
  calls `List.removeLast()` (Java 21+) and crashed in `image_picker_android:lintVitalAnalyzeRelease`;
  locally Gradle runs on Android Studio's JBR 25, CI now uses Temurin 25. Flutter warns that
  applying the Kotlin Gradle plugin will break in a future version (migrate to built-in Kotlin,
  FU-03). **Missing:** green CI, frame rates of BetterNotes
  on Linux, check on the tablet. Done 2026-11-29: PR #4 green (checks, APK, Linux); checked by the
  project owner on the tablet and on Linux ("everything works"), merged.
- [ ] **FU-02** Material/Cupertino out of the Flutter core (deprecated since 3.47, warned from
  3.50): `package:flutter/material.dart` → `package:material_ui/material_ui.dart` (57 imports),
  `cupertino.dart` → `cupertino_ui`, `GlobalMaterialLocalizations` / `GlobalCupertinoLocalizations`
  from those packages. Mechanical but touches most files; its own PR. Only infos until Flutter
  removes the old imports.
- [ ] **FU-03** Migrate the Android app to Flutter's built-in Kotlin (3.50 warns that applying the
  Kotlin Gradle plugin in `android/app/build.gradle.kts` will cause build failures in future
  versions; https://docs.flutter.dev/release/breaking-changes/migrate-to-built-in-kotlin/for-app-developers).

---

## Memory (found 2026-11-30 while measuring for tabs)

- [x] **M-01** Decoded images were never freed. `ImageModel` held a decoded `ui.Image`; pages
  leaving the loaded window dropped it without `dispose()`, and Dart's GC doesn't see the picture
  size, so it stayed in (GPU) memory, even after closing the document. Tablet, 369-page PDF
  note (slides, 2200×1650 px per page): graphics memory 143 → 565 → 974 MB after scrolling ~30 /
  ~60 pages. A throwaway check confirmed it (60 pictures dropped: 948 MB still held after 15 s;
  60 pictures disposed: back to 180 MB right away).
  Fix (option A, decided with the project owner): `ImageModel` keeps only the file bytes;
  `DecodedImages` holds the decoded pictures: pinned per document for its loaded pages (decoded
  ahead), a 64 MB reserve of other pictures (least recently used freed first), `release` on
  close. Painters look pictures up per paint. The PDF import and "insert image" no longer decode
  (the import used to decode every page). After the fix, same scroll: 143 → 214 → 214 MB; after
  closing 158 MB (start 112 MB). Tests: `decoded_images_test.dart`, image round trips.

## Phase 6: Project and platform

- [ ] **P6-01** One settings store. Today settings are split between SharedPreferences and JSON
  under `homeDirectory/config/` (`settings_notifier.dart:24`); changing the home directory loses
  the settings. Store settings in the app support directory, independent of the notes folder.
  Avoid concurrent read-modify-write of the config file.
- [ ] **P6-02** Review the forked Flutter widgets (`custom_gesture_detector.dart`,
  `custom_interactive_viewer.dart`) against upstream; document what was changed and reduce to a
  small subclass/wrapper where possible. The gesture detector redefines `RawGestureDetector` and
  `GestureRecognizerFactory` with the same names as Flutter's.
- [x] **P6-03** Android: `MANAGE_EXTERNAL_STORAGE` will likely be rejected by the Play Store;
  switch to scoped storage / SAF where possible. **(high)**
  - Found: export (`exportFilesWithPicker` in `file_manager_screen.dart`) turned the picked folder
    into a path (`FilePicker.getDirectoryPath`, deprecated) and copied with `dart:io`, which fails
    with `PathAccessException: Operation not permitted` without "All files access" (Android 16) and
    can't reach SD cards or cloud providers. The notes folder (app documents directory), import
    (`pickFiles`, streamed from `content://`) and images (system picker) need no permission.
  - Decided with the project owner 2026-11-29: option A, own method channel instead of a SAF
    plugin or one `saveFile` dialog per file.
  - Done 2026-11-29 (branch `p6-03/saf-export`): `FilePicker.pickDirectory` returns a tree URI;
    `exportEntities` (`lib/core/utils/file_export.dart`) sends it with the source paths to
    `MainActivity` (channel `betternotes/export`, `exportToTree`), which creates files and folders
    through `DocumentsContract` on a background thread and copies from the paths (no file content
    over the channel). Desktop keeps the `dart:io` copy (file URI). Exports never overwrite: on
    Android the provider renames (`name (1).ext`), on desktop the same `name (1).ext` (`freeName`),
    now also used by import (was `name_1.ext`, project owner) (test `file_export_test.dart`). Removed `MANAGE_EXTERNAL_STORAGE`, `READ/WRITE_EXTERNAL_STORAGE`,
    `READ_MEDIA_IMAGES`, `READ_MEDIA_DOWNLOADS` (merged manifest checked: none left).
    Checked on the tablet by the project owner 2026-11-29: export of files and folders, name
    clashes, import (`name (1)`) and image insert work without any storage permission.
- [~] **P6-04** Android release signing: built with CI-04 (`android/key.properties`, see there).
- [-] **P6-05** CI (GitHub Actions): moved to the CI section (CI-01..CI-08).
- [ ] **P6-06** README: project status (early), tested platforms, build instructions incl. Rust.
- [x] **P6-07** **(high)** Notes are lost on uninstall (data safety). On Android the notes folder
  is the app documents directory (private app storage), so uninstalling the app or clearing its data
  deletes every note; export (P6-03) was the only backup, and the folder can't be changed in
  the app (`changeHomeDir` is never called). Found 2026-11-29 during P6-03.
  **Decided with the project owner 2026-11-29:** A + B of these options: (A) `hasFragileUserData`,
  (B) automatic backup to a picked folder; not (C) a notes folder picked by the user (SAF tree:
  the `.bnf` code writes at offsets and appends, would mean rewriting the file I/O for content
  URIs, uncertain for cloud folders) and not (D) Android Auto Backup (25 MB per app, PDF imports
  exceed it). Backup only when the user saves (unlikely to uninstall in the middle of work), the
  backup mirrors the notes folder, a setting, and restore.
  **Done 2026-11-29 (branch `p6-07/backup`):**
  - **A:** `android:hasFragileUserData="true"`: Android 10+ offers to keep the app data on uninstall.
  - **B:** **Settings → Storage → Backup:** choose / change folder, back up now, restore, stop
    backing up; status "Last backup: …" or the last error. Stored in SharedPreferences
    (`backupProvider`, `lib/core/backup/backup_notifier.dart`), independent of the notes folder.
  - Runs after the save button and after closing a document (closing saves), in the background; a
    failure shows a snackbar (global `scaffoldMessengerKey`) and never blocks saving. Each run
    mirrors the whole notes folder (`<home>/betternotes`; not `config/`, see P6-01), so renames,
    deletes, moves and imports from the file manager reach the backup with the next save. Copies a
    file when its size differs or it is newer than its backup copy; deletes what is gone locally.
  - Runs while no open document is written (`OpenDocumentsNotifier.whileFilesIdle`, through
    `DocumentStore.exclusive` in the save chain), so it never copies a half-written `.bnf`.
  - Files are written under a temporary name (`.bnbackup-tmp`) and replace the old copy only when
    complete (providers that can't rename: overwritten in place); leftovers are deleted by the
    next backup and skipped by restore.
  - **Safety:** the backup goes into its own subfolder `FrogNotes backup` with a marker file
    (`.frognotes-backup`); a picked folder that has the marker is used directly. The mirror
    refuses to run without the marker. Picking a folder that already holds a backup asks
    **Restore** / **Replace backup** / Cancel, so a fresh install can't wipe the backup with its
    empty notes folder (after an uninstall Android drops the folder permission, so the folder is
    always picked again).
  - **Restore** never overwrites: missing notes are copied, identical ones skipped, different
    ones come back as `name (1).ext` (the import rule).
  - The sync logic is Dart (`lib/core/backup/backup_sync.dart`) over a small `BackupTarget`
    interface: `dart:io` on desktop, the Storage Access Framework on Android (`MainActivity`,
    channel `betternotes/backup`; persistable permission for the picked tree; file contents
    never cross the channel).
  - Tests: `backup_test.dart` (subfolder and marker, mirror incl. rename / move / delete / file
    ↔ folder, temp leftovers, refusal without marker, restore never overwrites, reinstall
    scenario), `document_store_test.dart` (exclusive runs between saves).
  - The file manager reloads the current folder when the settings close (restored notes showed
    up only after navigating; found on the tablet).
  Checked on the tablet by the project owner 2026-11-29 (crDroid, Android 16): uninstall dialog
  offers to keep the data, the folder permission lasts over restarts, backup to a local and a
  cloud folder, restore.

- [x] **P6-08** PDF import (current pdfx path, until M6): progress and resolution (project owner,
  2026-11-29, after a 300+ page PDF). Decided with the project owner: a small banner below the file
  manager's top bar instead of the full-screen loading page; browsing folders and the settings
  stay usable, opening notes, file operations and a second import are blocked meanwhile (option
  a); resolution adjustable in the developer settings, default 6 px per PDF point (432 dpi, was 2).
  Done 2026-11-29 (branch `pdf-import/progress-banner`, based on `p6-03/saf-export`): the import
  moved from the list widget into `pdfImportProvider` (`pdf_import_notifier.dart`), so it keeps
  running while the user navigates; `PdfImportBanner` shows "Importing name: n / total pages. Keep
  the app open." with a progress bar, then "Imported name" (hides after 4 s, list refreshed) or the
  error (until closed). Long press (selection), opening notes, PDFs and file import are refused
  with a message while it runs; a running selection / move / copy is cancelled when an import
  starts; back is blocked. **Settings → Advanced:** "PDF import resolution" 2× / 3× / 4× / 6×
  (`pdfPixelsPerPoint`), the longest side is capped at 8192 px (GPU texture limit). Test
  `pdf_import_banner_test.dart`. The old progress bar did move (checked in a test); with 300+
  pages one page is ~0.3 % of the bar. Checked on the tablet by the project owner 2026-11-29
  (300+ page PDF at 6×, banner, blocked actions): "perfect".
- [x] **FX-02** Pages that aren't loaded yet showed as A4 until they loaded, in every document with
  other page sizes (project owner, 2026-11-29; old issue, was in `NEEDS_FIX.txt`). Cause: the
  placeholders of the lazy-loading window were `PageModel(isTemp: true)` with the default size
  210×297; only page heights were stored in the file. Done 2026-11-29 (branch
  `fix/placeholder-page-size`, based on `pdf-import/progress-banner`): `pageWidths` in the
  document metadata next to `pageHeights`, kept in sync on page add / remove and page setup;
  placeholders get the page's width and height. Files from before: widths are guessed from the
  first page, and each page's real size is recorded when it loads (on open and in
  `loadWindowPages`) and saved with the document. Test `placeholder_size_test.dart`.
  Checked on the tablet by the project owner 2026-11-29.

---

## Editor tools (top bar, from TODO.txt)

Planned with the project owner 2026-11-29. Order: ET-01 → ET-02 → ET-03 → ET-04, all in one
branch (`editor-tools/tap-to-edit`, project owner's choice).

- [x] **ET-01** Tap to edit: in the tool, width and colour bars a tap on an item that isn't
  selected selects it, a tap on the selected item opens its menu, a long press opens the menu on
  any item (as before). Done 2026-11-29, checked on the tablet by the project owner.
- [x] **ET-02** Marker as a pen type (next to fountain pen). Done 2026-11-29, checked on the tablet by
  the project owner ("feels good"; a colour being drawn jumped above the other colours until pen-up,
  fixed: it keeps its place in the colour order, first appearance on the page).
  - Drawn **under all other ink**, whatever order the strokes were drawn in; the stroke being
    drawn too. Width = selected width (shared width bar) × `Stroke.markerWidthFactor` (4).
    Opacity `Stroke.markerOpacity` (0.4).
  - **Overlap-free geometry** (decided with the project owner after measuring): Rust merges the
    visible markers of one colour on a page into one mesh without overlaps (`engine/marker.rs`,
    `i_overlay` union + `i_triangle`), returned as `markers` chunks next to `ink`; cached per level
    and colour until a marker of that colour or the visible set changes; the merge runs outside the
    page lock. Different colours mix where they cross.
  - Markers being drawn / pending / erase pieces: drawn by `PagePainter` (not the live layer),
    each colour in one page-sized layer together with the page's merged markers of that colour,
    so pen-up shows no change. The page layer repaints during marker moves only. Selected markers
    are see-through as a group (above the ink while selected).
  - `Stroke.ink` (`pen` / `marker`); the byte is stored **after** the points, so strokes saved
    before still read (as pen). Classic renderer (D21): see-through colour, drawn in stroke order.
  - Measured 2026-11-29 on the tablet (throwaway benchmarks, Impeller **OpenGLES**, which the
    current Flutter uses on this tablet; frames out of 960 in 8 s at 120 Hz, 6 pages with 30
    markers each): plain alpha 952, layer per page **760**, one layer for all pages 938, darken
    blend **488** (needs a framebuffer copy on GLES). With 200 markers per page: layer per page
    618, darken 251. Merge cost (arm64): 30 markers 2.0 ms per page / 0.5 ms per pen-up; 200
    markers 19 ms / 6 ms. Visual check of the merged mesh (seams, holes) is done in the app.
  - Tests: `marker.rs` (crossing markers covered once), `mesh_page.rs` (markers out of the ink,
    merged, hidden, moved, removed), `document_file_test.dart` (round trip, old strokes read as
    pen), `random_operations_test.dart` (ink kept), `mesh_pen_up_test.dart` (marker drawn, stored,
    reopened).
- [x] **ET-03** Line tool curves. Done 2026-11-29, checked on the tablet by the project owner. Decided with the project
  owner:
  - Types line, arrow, **sine**, **zigzag**; **style** solid / dashed / dotted combines with every
    type (line menu). Arrow heads stay solid on dashed arrows (`StrokeDash.solidFrom`).
  - Curves (sine, zigzag) and dashed/dotted lines stay **open with handles** after pen-up
    (`editing/line_curve.dart`, unit tests `line_curve_test.dart`): end points (extend / turn),
    the curve itself (move), amplitude (first crest, across), period (end of the first wave, along),
    spacing (square beside the start, along; dashes keep their dash/gap ratio). A touch next to
    the curve only commits it (that touch draws nothing); switching tools, changing the line
    tool in its menu or leaving the page commits too. Committed as a **plain shape stroke**, one
    undo step. Solid lines and arrows commit at pen-up as before. Handles are sized in mm like the
    selection's (hit radius 3 mm).
  - With **snap to grid** the end handles snap and moving the curve goes in grid steps (amplitude,
    period and spacing stay free; drags are computed from where they started, so small moves add
    up). **Grid size** is a line tool setting (slider 1–20 mm, default 5 mm = checkered A4); it
    applies to solid lines and arrows too. (Project owner, 2026-11-29.)
  - The **shape tool** got the same grid size setting (it had 5 mm hard-coded as well).
  - Each line tool **remembers** amplitude, period, dash/gap and dot spacing (start: 3 / 10 / 3 / 2 /
    2 mm), saved with the tool.
  - Dashes are cut by the Rust geometry (`engine/dash.rs`, `stroke_mesh_dashed`): one stroke stays
    one object for eraser, selection and undo; the eraser treats it as continuous. Dots are
    discs of the stroke width. `Stroke.dash` is stored after the ink byte (older strokes read as
    solid). Classic renderer (D21): drawn solid.
  - Tests: `dash.rs`, `line_curve_test.dart`, `document_file_test.dart` / `random_operations_test.dart`
    (dash round trip), `mesh_pen_up_test.dart` (draw a sine, drag the amplitude, commit, remembered).
- [x] **ET-04** Pencil pen type. Done 2026-11-29, checked on the tablet by the project owner ("its good"). Decided with the project
  owner:
  - **Grain texture** fixed to the page (`rendering/pencil_grain.dart`: smoothed value noise,
    256 px over 6 mm, one texture **per colour**, made on first use; plain colour at the grain's
    average until it is ready). Pressure changes the **width** (fountain pen rule). Opacity
    `Stroke.pencilOpacity` (0.8) on top of the grain.
  - **Overlaps of different strokes get darker** (graphite), a stroke **never darkens where it
    overlaps itself**: Rust merges each pencil stroke on its own (`StrokeInput::mesh`, the marker's
    union), cached per level like every mesh. Pencil chunks are kept apart from pen chunks of the
    same colour (`ColorChunk.pencil`) but stay in drawing order. The stroke being drawn is not
    merged (UI thread, grows with the stroke): it goes into a layer with replacing blend
    (overlapping triangles write the same grain pixel), shown at the pencil opacity — the same
    picture as the merged mesh after pen-up.
  - Measured 2026-11-29 on the tablet (throwaway benchmark, OpenGLES, pages fully in pencil):
    1 page zoom 1×↔8× no cost (962/960). 6 pages: white grain + `ColorFilter` 449 frames over
    budget vs plain pencil 268–278 — the colour filter costs per draw call (same pattern as the
    R8-03 finding: zoomed out it's draw calls, not pixels); a **pre-coloured texture without filter
    272** (as fast as plain). Merge per stroke (3000 strokes, arm64): L0 +347 ms, L1 +134 ms, L2
    +89 ms, L4 +44 ms on the worker thread, once per stroke and level.
  - [-] **Rough edge** (geometry noise on width and position, `stroke_mesh_rough`): built and
    reverted 2026-11-29, project owner: "doesn't look good at all". Edges stay as they are; a soft
    feather (per-vertex alpha on the merged outline) is the remaining option, needs a benchmark.
  - Classic renderer (D21): see-through colour, no grain.
  - Tests: `pencil_strokes_are_overlap_free_and_kept_apart` (Rust), round trips with pencil ink,
    `mesh_pen_up_test.dart` (pencil drawn and stored).
---

## Tabs (from PLANNED_FEATURES / TODO.txt)

Planned with the project owner 2026-11-30, branch `feature/tabs`. Each tab is a file manager or one
open document (project owner's choice: a tab can show a file manager next to a tab with a
document). Reopening the last tabs on start and reordering tabs come later.

- [~] **TB-01** App shell and tab model. `lib/features/tabs/`: `tabsProvider` (`AppTab`: folder,
  docID/path), `AppShell` (tab strip + active tab, all tabs kept built offstage), `TabStrip`.
  `activeDocumentProvider` removed; `Editor(docID)`. The strip moved out of the editor top bar and
  sits above both screens. System back: editor → its file manager; file manager as before.
- [~] **TB-02** Several tabs: "+" (file manager tab in the last folder used), ✕ (saves; the last
  tab is replaced by an empty file manager tab), own folder and own zoom/scroll per tab. A note
  already open in a tab is shown there. Rename / move / delete of an open file (or a folder with
  one) is blocked with a message; copy / export wait for running saves. Tools stay shared.
  Tests: `tabs_test.dart`. To check on the tablet by the project owner.
- [~] **TB-03** Only a few documents loaded: setting "Loaded document tabs" (general settings,
  1–10, **default 5**, project owner 2026-11-30). Beyond it the document tab used longest ago (never
  the active one) is saved and closed but stays in the strip; shown again, it reopens at its page
  and zoom/scroll (since 2026-12-02 stored in the file for every document, see DV-01). A file moved or
  deleted meanwhile: message, the tab shows its file manager. Lowering the setting unloads at once.
  Measured on the tablet 2026-11-30 before deciding the default: dense perf test documents cost
  ~70–90 MB each when opened, ~150 MB after use; a PDF note only its loaded pages after M-01
  (it leaked ~14 MB per page scrolled past before). Checked on the tablet: 6th document unloads
  the first, switching back restores slides 15/16 at the same scroll position.
  Tests: `tabs_test.dart` (limit, reload at the page, file gone, lowering the setting).
- [~] **TB-04** Reorder tabs by dragging: long press and drag on touch (a plain swipe still scrolls
  the strip), drag at once with a mouse (desktop). `ReorderableListView` in `TabStrip`,
  `TabsNotifier.moveTab`; the active tab and every tab's state stay. Checked on the tablet
  2026-12-02 (drag, tap to switch afterwards). Tests: `tabs_test.dart` (moveTab, long-press drag).

## Feature benchmark items (docs/feature-benchmark.md)

Started 2026-12-02, branch `feature/reopen-position`. The `.bnf` format may change without
migration (the app is experimental, project owner 2026-12-02).

- [~] **DV-01** Documents reopen where they were left: page, scroll position and zoom. Stored in
  the metadata (`currentPage`, `view` = zoom and the document point at the editor's centre in mm,
  so it fits other screen sizes and orientations); `open()` reads only that page, its neighbours
  load while the editor already shows (reading the 3 dense perf pages kept the open spinner ~350 ms). Replaces the in-memory `TabView` of TB-03. Also: the red spacer above the loaded pages
  only shows in debug mode. Tests: `tabs_test.dart` (reopen at page and view). To check on the
  tablet by the project owner.
- [~] **TX-01** Text tool (2026-12-02): a tap opens a text box (or the one under it) for typing; the
  text gets the toolbar colour and the tool's font size (points, menu on the tool). Boxes are page
  elements like images: stored in the page record (`bnf-format.md`), in the undo history
  (`ModifyElementsCommand.addedTexts/removedTexts`), taken by the eraser as a whole, selected by
  the lasso (move, rotate, scale, delete, copy, recolour). Drawn by the page layer above images and
  markers (a highlighter goes under typed text, as on PDFs), under the ink. The default toolbar has the tool; toolbars saved before get it once.
  **Performance (measured on the tablet, `tool/text_perf_test.dart` writes `build/perf_text.bnf`:
  10 pages, 17 boxes and ~2,900 characters each):** first layout of a page 6–13 ms on the UI thread
  → 1–2 dropped frames per page change while scrolling (6 frames over budget, max build 25 ms);
  with layout limited to ~2 ms per frame (`TextLayouts`) 0 frames over budget. Raster of text
  pages 2.5–8.7 ms (fine at 120 Hz). Typing 200 characters into a long box: no frame over budget
  (max build 2.9 ms). On this machine (test font): layout 1.7 ms per page, paint 0.1 ms, encode and
  decode 0.4 ms, a keystroke's relayout 0.1 ms. Not measured: zooming (needs a pinch). Tests:
  `text_tool_test.dart`. To check on the tablet by the project owner. Open: font choice,
  bold/italic, alignment, a resize handle while typing; system font, so line breaks can differ
  between devices until a font is bundled.
