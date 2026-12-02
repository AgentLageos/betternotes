# App shell: startup, file manager, settings, PDF import, backup

Everything around the editor.

## Startup and navigation

```mermaid
sequenceDiagram
    participant M as main()
    participant RL as RustLib
    participant SP as SharedPreferences
    participant APP as MyApp
    participant S as settingsProvider / editorSetupProvider

    M->>RL: RustLib.init() (loads fn_renderer, runs init_app)
    M->>SP: loadStartupConfig(): homeDirectory, currentDirectory<br/>(default: app documents dir / frognotes)
    M->>APP: runApp(ProviderScope(platformProvider override))
    APP->>S: watch settings (theme, locale), read editor setup
    S->>S: load config/config.json, config/editor_setup.json<br/>from the home directory (async, state updates when done)
    APP->>APP: MaterialApp(home: AppShell)
```

## Tabs

`lib/features/tabs/`. The start screen is `AppShell`: the tab strip (`TabStrip`) and below it the
active tab. Each tab (`AppTab` in `tabsProvider`) is either a file manager (its own folder) or one
open document. Opening a note in a file manager tab turns that tab into the editor; the editor's
back arrow (and the system back button) saves and closes the document, and the tab shows its file
manager again in the same folder. "+" adds a file manager tab in the last folder used; ✕ closes a
tab (saving its document). There is always at least one tab. Tabs are reordered by dragging
(long press on touch, direct drag with a mouse; `TabsNotifier.moveTab`).

All tabs stay built (inactive ones offstage, tickers off), so each keeps its folder, selection,
zoom and scroll. Only the "loaded document tabs" setting (default 5) keep their document open: beyond
it the document tab used longest ago is saved and unloaded (`AppTab.docID` null, `docPath` kept);
shown again, it reopens at its page and zoom, which closing stored in the file (`view` in the
`.bnf` metadata, like every document). `tabsProvider` only maps tabs to docIDs; documents are opened and closed through
`openDocumentsProvider`, so the PDF import's temporary document is never a tab. A note that is open
in a tab already is shown there instead of being opened twice; renaming, moving or deleting a file
that is open in a tab (or a folder containing one) is blocked (`blockedByOpenTab`); copy and export
wait until no open document is being saved (`whileFilesIdle`).

```mermaid
flowchart LR
    FM["file manager tab"] -- "tap .bnf → LoadingPage → tabs.openDocument" --> ED["document tab (Editor)"]
    ED -- "back: close document, backup, save editor setup" --> FM
    FM -- "settings icon → push" --> SET["SettingsPage (over the shell)"]
    SET -- pop --> FM
```

Navigation uses plain `Navigator` (P4-05) for pages above the shell (settings, loading page,
dialogs).

## File manager

`lib/features/file_manager/`. Browses the folder of its tab with plain `dart:io`. The last folder
used is kept in `platformProvider.currentDirectory` (and prefs): new tabs start there, and on
Android the first tab starts there.

```mermaid
flowchart TD
    FMS["FileManager screen<br/>mode: browse / select / move / copy"]
    FMS --> TOP["top bars:<br/>FileManagerTopBar (browse)<br/>…TopBarEdit (selection)<br/>…MoveBar / …CopyBar"]
    FMS --> LIST["FileManagerList<br/>folders, .bnf notes, .pdf files"]
    FMS --> BAN["PdfImportBanner"]
    LIST -- ".bnf" --> OPEN["tabsProvider.openDocument(tabID, path)<br/>→ openDocumentsProvider.open(path)"]
    LIST -- ".pdf" --> IMP["pdfImportProvider.start(path)"]
    LIST -- folder --> NAV["_loadDir"]
    TOP --> NEW["CreateNewFile (createDocumentFile)<br/>CreateNewFolder, Rename, Delete"]
    TOP --> EXP["export / import with picker<br/>(core/utils/file_export.dart)"]
```

Opening notes and file operations are blocked while a PDF import runs.

## PDF import

`PdfImportNotifier` runs in a provider (not a widget), so it continues while the user browses or
opens the settings. The PDF is copied unchanged into the new note as a `pdf` block; each PDF page
becomes a page with a `pdfBackground` (block ID, page index) in the PDF page's size (D8, M6).
Only the page count and sizes are read (pdfium in Rust), so the import takes as long as copying
the file. A password-protected PDF waits in the banner for its password; the note then stores a
copy without encryption (R3-05).

```mermaid
sequenceDiagram
    participant FM as File manager
    participant PI as importPdf
    participant R as Rust (pdfium thread)
    participant BR as BnfRepository

    FM->>PI: start(pdfPath)
    PI->>R: pdfOpen(pdfPath, password?) → page sizes
    Note over PI,R: password missing/wrong → banner asks, retry(password)
    PI->>R: pdfSaveDecrypted (only with a password) → temp file
    PI->>BR: create "x.bnf.import.tmp" + write(pages, pdfFiles: {id: pdf})
    PI->>PI: rename to free name "x.bnf" / "x (1).bnf"
    PI-->>FM: finished (banner for 4 s) or error
```

Pages are drawn by `PdfPageImages` (`rendering/pdf_pages.dart`), see the editor UI.

Developer setting "Import PDFs as images (old import)": `importPdfAsImages` renders every page
once into a JPEG background image at the chosen resolution, like the import before M6, with page
progress in the banner; the PDF is not stored.

## Settings

```mermaid
flowchart LR
    subgraph pages["SettingsPage sections (components/)"]
        G["General (language)"]
        D["Design (dark mode, colours)"]
        E["Editor (renderer, selection highlight, …)"]
        DOC["Document (default page)"]
        STO["Storage (notes folder, backup)"]
        DEV["Developer (debug mode, coarse overview)"]
        AB["About (licenses)"]
    end
    pages --> SN["SettingsNotifier<br/>Settings (immutable)"]
    SN --> CFG["config/config.json"]
    SN --> TH["MaterialApp theme / locale"]
    SN --> MRE["meshRendererEnabledProvider"]
    SN --> MCO["meshCoarseOverviewProvider"]
    DOC --> ESN["EditorSetupNotifier<br/>defaultPage"]
    STO --> PLN["PlatformSettingsNotifier<br/>(SharedPreferences)"]
    STO --> BKN["BackupNotifier"]
```

The renderer flags are separate providers so documents do not depend on the settings file (tests
can set them directly).

## Backup

Mirrors the notes folder into a folder the user picked; runs after the user saves (save button,
closing a document) and can be restored. It never touches saving or lazy loading.

```mermaid
flowchart TD
    SAVE["save button / close editor"] --> BAS["BackupNotifier.backUpAfterSave()<br/>(background, snackbar on failure)"]
    BAS --> LOOP["_backUpLoop: one run at a time,<br/>one more if requested meanwhile"]
    LOOP --> IDLE["OpenDocumentsNotifier.whileFilesIdle<br/>(waits for and blocks saves of all open files)"]
    IDLE --> MIR["mirrorToBackup(target, rootID, notesFolder)<br/>copy new/changed, delete removed"]
    MIR --> T{"BackupTarget"}
    T -- desktop --> DIR["DirectoryBackupTarget (dart:io)"]
    T -- Android --> SAF["SafBackupTarget<br/>method channel frognotes/backup<br/>(Kotlin copies files, contents never cross the channel)"]
```

Safety rules (from `backup_sync.dart`): the backup goes into its own subfolder `FrogNotes backup`
marked with `.frognotes-backup`; mirroring refuses to run without the marker; an existing backup
is reported when a folder is picked so the user can restore or replace it instead of a fresh
install wiping it; files are written under a temporary name and replaced only when complete.
