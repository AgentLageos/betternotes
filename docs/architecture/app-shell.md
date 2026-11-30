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

    M->>RL: RustLib.init() (loads bn_renderer, runs init_app)
    M->>SP: loadStartupConfig(): homeDirectory, currentDirectory<br/>(default: app documents dir / betternotes)
    M->>APP: runApp(ProviderScope(platformProvider override))
    APP->>S: watch settings (theme, locale), read editor setup
    S->>S: load config/config.json, config/editor_setup.json<br/>from the home directory (async, state updates when done)
    APP->>APP: MaterialApp(home: FileManager)
```

Navigation uses plain `Navigator` (P4-05):

```mermaid
flowchart LR
    FM["FileManager<br/>(start screen)"] -- "tap .bnf → LoadingPage → open → pushReplacement" --> ED["Editor"]
    ED -- "back: close document, backup, save editor setup → pushReplacement" --> FM
    FM -- "settings icon → push" --> SET["SettingsPage"]
    SET -- pop --> FM
```

## File manager

`lib/features/file_manager/`. Browses the notes folder (`platformProvider.currentDirectory`
below `homeDirectory`) with plain `dart:io`.

```mermaid
flowchart TD
    FMS["FileManager screen<br/>mode: browse / select / move / copy"]
    FMS --> TOP["top bars:<br/>FileManagerTopBar (browse)<br/>…TopBarEdit (selection)<br/>…MoveBar / …CopyBar"]
    FMS --> LIST["FileManagerList<br/>folders, .bnf notes, .pdf files"]
    FMS --> BAN["PdfImportBanner"]
    LIST -- ".bnf" --> OPEN["openDocumentsProvider.open(path)<br/>activeDocumentProvider = docID"]
    LIST -- ".pdf" --> IMP["pdfImportProvider.start(path)"]
    LIST -- folder --> NAV["_loadDir"]
    TOP --> NEW["CreateNewFile (createDocumentFile)<br/>CreateNewFolder, Rename, Delete"]
    TOP --> EXP["export / import with picker<br/>(core/utils/file_export.dart)"]
```

Opening notes and file operations are blocked while a PDF import runs.

## PDF import

`PdfImportNotifier` runs in a provider (not a widget), so it continues while the user browses or
opens the settings. Each PDF page becomes a page whose `backgroundImage` is the rendered page
(`pdfx`). This is a stopgap until PDFs are stored and rendered by pdfium in Rust (D8, M6).

```mermaid
sequenceDiagram
    participant FM as File manager
    participant PI as PdfImportNotifier
    participant OD as OpenDocumentsNotifier
    participant DN as DocumentNotifier

    FM->>PI: start(pdfPath)
    PI->>PI: open PDF (pdfx), free name "x.bnf" / "x (1).bnf"
    PI->>PI: createDocumentFile(empty document)
    PI->>OD: open(notePath) → docID
    loop each PDF page
        PI->>PI: render at pdfPixelsPerPoint (≤ 8192 px side)
        PI->>DN: modifyPages([page with backgroundImage]) + saveDoc
        PI-->>FM: state.done = i (banner progress)
    end
    PI->>OD: close(docID)
    PI-->>FM: finished (banner for 4 s) or error
```

## Settings

```mermaid
flowchart LR
    subgraph pages["SettingsPage sections (components/)"]
        G["General (language)"]
        D["Design (dark mode, colours)"]
        E["Editor (renderer, selection highlight, …)"]
        DOC["Document (default page)"]
        STO["Storage (notes folder, backup)"]
        DEV["Developer (debug mode, coarse overview, PDF resolution)"]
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
    T -- Android --> SAF["SafBackupTarget<br/>method channel betternotes/backup<br/>(Kotlin copies files, contents never cross the channel)"]
```

Safety rules (from `backup_sync.dart`): the backup goes into its own subfolder `BetterNotes backup`
marked with `.betternotes-backup`; mirroring refuses to run without the marker; an existing backup
is reported when a folder is picked so the user can restore or replace it instead of a fresh
install wiping it; files are written under a temporary name and replaced only when complete.
