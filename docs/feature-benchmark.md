# Feature benchmark

Where BetterNotes stands against the features people expect from a mature handwriting app, what
it already does better, and what is worth doing next. The benchmark is the feature set of the
best commercial note apps, used as a yardstick, not as a template to copy.

As of 2026-11-30 (master at `aed7333`), updated 2026-12-03 for text boxes, M6 PDFs and file
manager thumbnails. Nothing here is a decision; items only go into
[ROADMAP.md](../ROADMAP.md) after discussing them.

## Why BetterNotes exists

The project started in early 2025 because there was no good open-source handwriting app, and
the best commercial one does not run properly on Android. Good open-source note apps exist, but
they all lack things that matter for real use: large documents, importing large PDFs, importing
password-protected PDFs and so on. BetterNotes aims to be the open alternative that handles
these.

## What BetterNotes already does better

### Large documents
- Documents are lazy-loaded: only a window of pages around the current page is in memory, and
  `.bnf` files are read by range instead of whole, so page count doesn't limit the app.
- The GPU mesh renderer (Rust) keeps strokes sharp at every zoom level, with no blurry tiles
  while zooming, also on dense pages.
- PDF import is instant: the PDF is stored unchanged inside the note and pages are rendered by
  pdfium when shown, sharp at every zoom. A 369-page, 22.6 MB PDF imports in about 2 s on the
  tablet. Password-protected PDFs import too (asked once).

### Your files stay your files
- Notes are plain files in plain folders on disk, in a notes folder the user picks, not in a
  closed library that notes have to be exported from.
- The `.bnf` format is open and documented ([bnf-format.md](bnf-format.md)), and saving is
  crash-safe (append-only blocks, a single root-pointer switch, compaction by atomic rename).
- Backup mirrors the notes folder into any folder the user picks (on Android through the Storage
  Access Framework). It can be restored, never overwrites a foreign folder (marker file), and
  doesn't depend on any cloud. Any sync tool that works on folders (Syncthing, Nextcloud, a USB
  stick) works with it.
- Notes survive uninstalling the app (P6-07).

### Open and cross-platform
- Open source (MIT); anyone can read, fix and extend it.
- Runs on Linux, Windows and Android today from one codebase, with the same editor everywhere,
  instead of a full version on one platform and reduced ports elsewhere.

### Tools you set up yourself
- The tool bar, colours and widths are all user-defined: any number of tools of each type, each
  with its own settings (e.g. two fountain pens with different pressure, a marker, a pencil),
  instead of a fixed set of tools with favourite colours per tool.
- Finger drawing can be turned on per tool, not only globally.

### Shapes and lines
- 8 shapes (line, arrow, rectangle, circle, triangle, pentagon, hexagon, octagon), drawn from a
  corner or from the centre.
- The line tool has straight lines, arrows, **sine and zigzag curves**, each solid, dashed or
  dotted, with handles to adjust the curve before it is committed. Typical note apps have
  nothing like the curves.
- **Shape recognition** (pen option): holding the pen still at the end of a stroke turns a drawn
  line, rectangle, triangle, other quadrilateral, circle or ellipse into a clean shape; edges close
  to horizontal/vertical are aligned.

### Selection, eraser, laser
- Selection by lasso **or rectangle**; move, rotate, scale, delete, copy and recolour.
- Eraser can remove whole strokes or cut them (partial eraser), with a round or square tip.
- Laser pointer with three endings: fade, trail, instant.

### Look of the ink
- Marker strokes of one colour merge instead of getting darker where they overlap, and they sit
  under the ink, like a real highlighter.
- Pencil with a grain texture; fountain pen with pressure.

## Missing benchmark features

Grouped by how much a daily user would miss each one.

### 1. Basics people expect on day one
- **Text boxes** exist now (text tool, 2026-12-02): typed text in boxes with font size and colour,
  movable, scalable and erasable like other elements. Missing for now: fonts to choose from,
  bold/italic, alignment, a handle to resize the box while typing.
- **Page management.** The top bar only adds and deletes the current page. Missing: a page grid
  with thumbnails, reordering, duplicating, moving pages between documents, go to page,
  bookmarks and an outline.
- **Export and sharing.** Export copies `.bnf` files to a folder. There is no export to PDF or
  images, so notes can't be sent to anyone who doesn't use BetterNotes. (Lossless PDF export is
  under *Later / optional* in the roadmap.)
- **Reopen the documents that were open** when the app was closed. (Documents already reopen at
  their last page, scroll position and zoom.)

### 2. PDFs
- No text selection, links or search in imported PDFs yet. The original PDF is stored in the note
  now (M6), so these build on pdfium's text API without format changes.

### 3. Page variety
- Backgrounds are lined only (spacing, line width, colour). Expected: grid, dotted, Cornell,
  planners and custom templates from any PDF. Grid and dotted should be cheap, since backgrounds
  are already strokes (`backgroundStrokes`).
- No document covers, no landscape/infinite-canvas pages, no choice between vertical and
  horizontal scrolling.

### 4. Organising
- The file manager has a grid and a list view with thumbnails of each note's first or last page
  (and of PDF files), folders first (2026-12-03). Missing: favourites or recent documents, search
  across documents.

### 5. Writing aids
- **Zoom window**: a magnified strip for writing small text. Widely used on tablets and more
  useful still on phones.
- **Tape tool**: covers ink and reveals it on tap, for studying.
- Stickers and a library of reusable elements.
- Selection extras: cut/paste between pages and documents, screenshot of a selection.

### 6. Large features, probably not worth matching for now
- Handwriting search and handwriting to text (needs OCR / an ML model).
- Audio recording synced to the ink.
- Cloud sync and collaborative notebooks. The folder-based design already lets users bring their
  own sync.
- AI features: summaries, word completion, maths help, flashcards.

## Suggested order

The drawing core and large-document handling are in good shape; the gap is everything around
the ink, plus the PDF features the project was started for.

1. Page grid with reorder / duplicate and go to page: long documents are hard to navigate
   without it.
2. PDF export: until it exists, notes can't leave the app.
3. ~~Text boxes~~ (done 2026-12-02; fonts, bold/italic and alignment still missing).
4. ~~M6 PDFs including password-protected PDFs~~ (done).
5. Quick wins: grid and dotted backgrounds, reopen the last open documents (tabs are not restored
   after a restart yet), ~~file manager thumbnails~~ (done 2026-12-03).

OCR, audio, cloud sync and AI stay out of scope; the local, open-file approach is a deliberate
difference, not a gap.

## iOS release and supporter unlock

A future plan, not scheduled; the direction as of 2026-11-30. The other platforms come first:
they cost nothing to publish, and the app still needs the missing basics above before an iOS
release makes sense.

BetterNotes stays free on every platform. On iOS, the Apple developer account costs $99 a year,
so the iOS version gets an optional one-time **supporter unlock** (around $2.99). It is meant to
let people support the project and cover the account, not to generate income.

### What stays free and what is unlocked
- **Every actual feature is free on iOS too**: all tools, PDFs, export, backup, page management.
- **Free basics**: dark mode (people need it for their eyes and at night), and the basic page
  backgrounds every note app has: blank, lined, grid, dotted. Importing your own PDF as a
  background stays free, since PDFs are core to the project.
- **Supporter unlock (cosmetic only)**: custom colour themes and accent colours, special page
  backgrounds (e.g. Cornell, planners, music staff, maths grids, images as backgrounds),
  alternative app icons, extra palettes for the tool bar and page colours.
- On all other platforms the supporter items are simply free.

### How
- One app with a non-consumable in-app purchase, not separate free and paid apps (Apple rejects
  near-duplicate apps under guideline 4.3, and unlocks inside an iOS app must use in-app
  purchase, guideline 3.1.1). An optional tip on top is possible.
- The lock exists only in the iOS build: a build flag (e.g. `--dart-define=SUPPORTER_LOCK=true`)
  set only by the iOS CI job. One codebase; the code stays open, and anyone building it
  themselves gets everything, which is fine for a supporter model.
- A "Restore purchases" button is required by Apple.
- The app must not point to the free versions on other platforms from inside the iOS app.

### Costs and obligations
- $99 a year for the developer account. With Apple's Small Business Program (must be applied
  for) Apple takes 15%, so about 40 unlocks a year cover the account.
- **EU trader status**: selling anything, including a cosmetic unlock, means declaring as a
  trader under the Digital Services Act, and Apple then shows name, address, phone and email
  publicly on the EU store page. Plan for a business or c/o address before publishing.
- Apple handles VAT as the seller; the income is still taxable in Germany (to be checked with a
  tax advisor, possibly a business registration as Kleinunternehmer).

### Needed before an iOS release
- iOS build and signing in CI (CI-08) and a test on real devices, including the mesh renderer on
  Metal (R5-01).
- Notes folder visible in the Files app (`UIFileSharingEnabled`,
  `LSSupportsOpeningDocumentsInPlace`) and backup to a user-picked folder through
  security-scoped bookmarks (the iOS counterpart to the Android SAF path).
- Apple Pencil checks: palm rejection, double-tap to switch tools.
- The in-app purchase, the build flag and the restore button.
