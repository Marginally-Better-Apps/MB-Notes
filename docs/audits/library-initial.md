# Library, navigation, and settings audit

Reviewed October 6, 2026. This audit covers the working tree, including existing uncommitted changes. No app code was changed for this review.

## Evidence and design guidance

The source review covers `MBNotes/Library`, `MBNotes/Settings`, scene presentation, library storage, and the existing interaction tests. I also inspected `/tmp/phone-library.png`, `/tmp/ipad-library.png`, and `/tmp/ipad-theme.png`. Those captures date to October 4. They show the library composition and system navigation controls, but their icon previews predate the current brand assets. Fresh captures are required before accepting the overhaul.

The supplied Uncodixfy skill supports restrained hierarchy, ordinary controls, consistent spacing, and functional labels. Its web-specific sidebar widths and its blanket ban on glass should not override this app's explicit native Liquid Glass requirement. Keep glass in system bars and menus. Use plain backgrounds for library content. Existing flat folder glyphs and hairline thumbnail borders are a useful starting point.

Keep SwiftUI and UIKit. PencilKit, document scanning, Files integration, multitasking, native search, VoiceOver, and existing UI tests already depend on the native app. A React Native migration would add work without solving the failures below.

## Existing features to preserve

| Area | Current behavior and source |
| --- | --- |
| Navigation | Native split navigation, All Notes, Recents, Recently Deleted, expandable folder tree, nested folders, per-scene restoration, deleted-folder fallback. `RootView.swift:4`, `:48`, `:101`, `:164`. |
| Creation | One-tap note using last paper, configurable notebook, whiteboard, folder, subfolder, blank-space long press, blank-space double tap. `FolderView.swift:336`, `:415`; `NewNoteSheet.swift:108`; `RootView.swift:145`; `LibraryBlankSpace.swift:42`. |
| Notebook options | Name, cover, color, optional title page, paper, Letter/A4/A5, landscape. `NewNoteSheet.swift:123`. |
| Organization | Gallery/list, edited/created/title sort, pinned notes, date groups, multi-select move/delete, drag to folder, folder color and symbol, rename, duplicate. `FolderView.swift:160`, `:191`, `:293`, `:304`; `LibraryItemMenu.swift:22`; `FolderEditorSheet.swift:16`. |
| Item sharing | PDF export except whiteboards, MB Notes archive, iPad Open in New Window. `LibraryItemMenu.swift:23`. |
| Search | All-library or direct-current-folder scope, title/tag/typed text/handwriting/imported text/transcript search, highlighted snippets, match counts, opening matching page. `Search.swift:21`, `:29`, `:90`. |
| Imports | Files picker, multiple selection, drag/drop, external Open in app, system document scanner, PDF, images, Office/iWork/OpenDocument, RTF/text/Markdown/HTML, note archives, packs. `FolderView.swift:101`, `:455`; `SceneModel.swift:59`; `DocumentImporter.swift:34`. |
| Trash | 30-day retention, Recover, Recover All, Delete Now, Empty Recently Deleted, confirmation for permanent deletion. `CollectionViews.swift:59`. |
| Appearance | Theme, light/dark/system, optional icon matching, icon previews. `SettingsView.swift:25`, `:123`. |
| Writing settings | Page direction, new page size, finger drawing, shape snapping, undo/redo gesture switch and gesture explanation. `SettingsView.swift:43`. |
| Recording settings | Live transcript, post-processing transcript, speakers, filler detection, audio cleanup, cleaned playback. Model availability explains disabled controls. `SettingsView.swift:73`, `:106`. |
| Intelligence | Off/Apple/local/remote backends, provider presets, base URL, keychain API key, model discovery, connection test. On-device downloads, cancellation, retry, enable/disable, delete, custom local repository, storage usage. `SettingsView.swift:176`; `ModelsView.swift:10`. |
| Packs | Installed pack browser/details, Files or link installation, drop, preview, update, share, remove, load errors, licensing. `PacksView.swift:15`, `:225`. |
| About and privacy | Version, repository/docs links, licenses, model credits, storage location, provider privacy statement. `SettingsView.swift:300`. |
| Keyboard and accessibility | Keyboard commands, native labels, rich note accessibility descriptions, selected traits, accessibility-size fallback to list. `MBNotesApp.swift:110`; `LibraryTiles.swift:226`; `FolderView.swift:52`. |

## Priority 0: reachable actions and truthful collections

1. **Most creation/import actions have no visible entry point in a populated library.** `creationMenu` is declared at `FolderView.swift:350` and never included in a rendered menu. The visible compose action creates only a note. Notebook, Whiteboard, Scan, and Import require a blank-space long press or hardware keyboard. New Folder has a sidebar action, but it creates at root. In the iPhone capture, neither the compose symbol nor More suggests the long-press dependency. Add a visible labeled Add menu that contains every creation/import action, while preserving one-tap compose. Blank-space gestures may remain shortcuts. E2E must create each note kind and import a document through visible controls.

2. **All Notes does not contain all notes.** `RootView.swift:157` renders `FolderView` at the library root; `FolderView.swift:473` reads only direct children. Notes inside School disappear from this screen. The old screenshots visibly show a School folder containing one item and no note under All Notes. Search's All Notes scope does search descendants, making the mismatch worse. Separate the real all-note collection from the filesystem-root folder browser, or rename the latter Library and expose an actual All Notes collection. Verify a nested note appears exactly once in All Notes and remains in its folder.

3. **Rename in Recents does nothing.** Recents uses the shared `LibraryItemMenu`, which always offers Rename at `LibraryItemMenu.swift:48`, but supplies `rename: { _ in }` at `CollectionViews.swift:43`. Route the shared action to a real rename presentation. Test saved title and ordering after leaving/reopening Recents.

4. **Selection behavior changes with layout.** Gallery toggles selection before opening at `FolderView.swift:215`. List row Buttons always navigate/open at `:251` and `:253`, even during editing. `List(selection:)` may provide system selection controls, but tapping the primary row still executes its Button action. Use one action dispatcher for both layouts, then verify tapping a row in Select mode leaves the library visible and updates selection. Also give selected folders a visible marker. `FolderTile` accepts only drop highlighting at `LibraryTiles.swift:61`; the selected state is passed only to `NoteTile` at `FolderView.swift:228`.

5. **Renaming or moving the current folder can strand navigation.** Folder rename discards the new URL at `FolderView.swift:113`; customize keeps the new URL local at `FolderEditorSheet.swift:94`; MoveSheet changes its location at `LibraryItemMenu.swift:111`. Root selection and navigation paths retain old URLs. The next reload reads an absent path and renders No Notes. Introduce a shared location-change event or navigation model that replaces affected paths, including descendants. Test rename/move of the currently displayed folder, then create/reopen a note at its new location.

## Priority 1: predictable navigation and search

| Finding | Consequence | Required fix |
| --- | --- | --- |
| Settings and collections live only in the sidebar, while compact startup prefers detail. `RootView.swift:40`, `:117`. | On iPhone, All Notes opens with an unlabeled back chevron. Settings requires returning to another screen. On iPad the captured collapsed sidebar makes collections equally invisible. | Keep native Folders/back navigation on phone with an explicit destination label. Put Settings in the library More menu or visible navigation screen. Keep a useful sidebar open by default when width permits. |
| Recents is edited-order, despite copy saying opened or edited. `CollectionViews.swift:15`, `:37`; `LibraryStore.swift:133`; `SceneModel.swift:45`. | Opening an old note does not move it to the top. | Either implement last-opened recency or label the collection Recently Edited and match its empty-state copy. |
| Search claims folder names in its source comment but never searches folders. `Search.swift:27`, `:33`. | A person searching School cannot navigate to School unless a note also contains that word. | Add folder results if supported by the UX, or remove the unsupported claim. |
| Search starts with `results=[]` and renders no-results while asynchronous work is pending. `FolderView.swift:74`; `Search.swift:97`. | Every query can briefly announce failure; old results can also stay visible during a new query. | Track idle/searching/finished/failed, clear stale results, and only show No Results after the search finishes. |
| Search task cancellation is not checked after the debounce and the detached task is not linked to parent cancellation. `FolderView.swift:76-81`. | Typing can launch several complete library scans. | Check cancellation after debounce and propagate cancellation to the actual search. Search errors should have a retry state. |
| This Folder only searches direct notes; there is no ancestor label in global results. `Search.swift:33`, `:104`. | People cannot tell where same-titled notes belong, and folder scope may miss nested notes. | Define the scope clearly. Show folder path below the result title. Use separate date/snippet lines instead of competing text in one HStack. |
| Sidebar Delete does not use the populated-folder confirmation used by gallery. `RootView.swift:148`; `FolderView.swift:440`. | The same folder gets different destructive behavior based on where the person acts. | Share the same deletion coordinator and confirmation rules across sidebar/gallery/list/selection. |
| Multi-delete only confirms when exactly one folder is selected. `FolderView.swift:440`. | Selecting several populated folders bypasses the check. | Define a consistent policy for reversible deletion and explain the 30-day recovery once. If confirming populated folders, include them in multi-delete. |
| Move dismisses its sheet even after failure. `LibraryItemMenu.swift:110-112`. | The chooser disappears and may cover or misplace the error presentation. | Dismiss on success; keep the current destination visible after an error. |
| Move root is named Library while the main root is All Notes; new destination folders always go in root. `LibraryItemMenu.swift:79`, `:97`. | Terminology and creation location change inside a move operation. | Use one root name, show current destination, and create subfolders within that destination. |
| Restored selection validates missing folders only through `onChange`. `RootView.swift:62`, `:169`. | An already-selected stale folder can restore without a fallback. | Validate during restoration and after library changes, including moved/deleted ancestors. |
| Sidebar/list folder icons discard customized symbols. `RootView.swift:136`; `LibraryTiles.swift:201`. | A person loses the visual identity assigned in Customize when changing layout. | Use the chosen symbol consistently, with color as a secondary cue. |
| Errors from the Files picker and document scanner are ignored. `FolderView.swift:106`; `DocumentScanner.swift:42`. | Failed imports/scans disappear with no explanation. | Ignore user cancellation only; display actual errors and preserve the library destination. |

## Priority 2: visual clarity and accessibility

The phone's three-column gallery has narrow previews and footnote titles. On a small phone, long names become repeated two-line fragments. `FolderView.swift:162` fixes three columns irrespective of actual available width, and `LibraryTiles.swift:144` uses footnote text. Use two columns below a measured minimum thumbnail width, then three only when titles and previews fit. Keep list available and preserve the existing accessibility-size list fallback.

Pinned, Folders, and Notes share one gallery, but folder glyphs are shorter than document thumbnails. It leaves unused vertical space across mixed rows. Grouped sections are sensible, but folder rows can be a compact list above the note grid. Folder naming should lead; a large colored shape should not dominate a sparse library. Preserve color and symbol customization.

The library currently has no decorative panels or fake metrics. Keep it that way. Existing system navigation/search glass is enough. The historical iPad capture shows a nearly empty full-width content region with its navigation hidden. An open sidebar, responsive content width, and a real all-note collection will improve orientation without inventing a dashboard.

Color swatches have 36-point explicit frames at `NewNoteSheet.swift:95`, below the 44-point touch target expected elsewhere in this app. Retain a 28-36-point visible swatch inside a 44-point Button frame. White selection ticks are also hard to read on light custom colors. Use a contrast-aware tick or a separate selection ring. Verify custom colors, VoiceOver names, and largest Dynamic Type.

The folder Name form depends on a centered placeholder at `FolderEditorSheet.swift:23`. The notebook name and remote provider inputs also rely on placeholders. Give persistent Name, Base URL, API Key, and Model labels in forms, especially after values exist. Maintain readable native font sizes. Long technical URLs/repository names should wrap or scroll without compressing Download, Use, or cancel controls.

Model rows combine purpose, vendor, progress, download size, enable controls, and state inside one HStack at `ModelsView.swift:95`. Download/retry controls use small capsules at `:165` and `:180`. Prefer ordinary native buttons with full touch areas; move dense status below the title. Give every model toggle a model-specific accessibility label. Present details or advanced custom-repository configuration on a secondary page if narrow layouts clip.

The root Settings form contains 17 preference controls before AI, Models, Packs, and About. The feature groups are coherent, but this page grows beyond a few screens. Keep Appearance, Writing, Recording, Intelligence, Content, and About as clear rows or short sections. Put recording processing details together on a dedicated page. Preserve every option and the explanation of offline/on-device behavior.

AI Test shows an ellipsis while running and permits repeated taps at `SettingsView.swift:260`. Load Models likewise permits duplicate work at `:235`. Use a labeled connection test with explicit running/success/failure state and disable only the action currently running. Show errors as errors rather than indistinguishable secondary footnotes. Do not turn provider setup into onboarding required for writing notes.

The Theme page applies icons on disappearance and writes any error into the page that has just disappeared at `SettingsView.swift:165-171`. Report icon failures in the still-visible Settings page. Preserve immediate theme changes and the opt-in icon matching switch.

Pack link entry accepts any parseable URL, while `SceneModel.swift:119` silently ignores non-HTTPS. Validate at the field and report the problem. `PacksView.swift:90` currently lets invalid or unsupported input disappear without installing anything. Keep the existing install/update preview and embedded-content retention on removal.

## Recommended native structure

- iPhone opens a real All Notes collection. Its navigation leading action visibly identifies Folders. More contains view/sort/select and Settings. A visible Add menu contains New Notebook, New Whiteboard, New Folder, Import, and Scan where supported. Compose remains a direct one-tap note action.
- iPad uses the same collections and actions in a split view. The sidebar stays open at useful widths, collapses in narrow multitasking, and keeps folder drag/drop. Note editing can retain full-screen presentation for focus; iPad Open in New Window remains available.
- Library presentation and library actions share a small coordinator for rename, move, delete, selection, and current-location repair. Gallery/list/Recents/sidebar do not implement competing versions of the same action.
- A shared collection configuration defines folder contents versus all notes versus recents. Labels, search scope, sorting, creation destination, and empty states derive from that configuration.
- Settings keeps native forms and separate feature pages. Avoid decorative gradients, promotional copy, and oversized custom controls. Preserve brand tint and system Liquid Glass bars.

## Acceptance evidence needed

The existing gate covers compose, blank-space creation, some folder menus, duplicate, and whiteboard interactions. It does not prove that a first-time user can find creation/import, that list selection works, that Recents Rename saves, or that navigating a renamed folder remains valid. New UI tests should click visible controls and inspect durable results.

Required library tests include visible Add actions; nested-note inclusion in All Notes; gallery and list multi-selection without opening notes; folder selection markers; Recents rename/pin/move/delete; currently open folder rename/move; populated-folder delete/recover through sidebar and gallery; search pending/no-results/results/cancel; reopening a result at its matching page; persisted layout/sort; accessible Settings entry from phone; and content remaining intact after restart.

Capture iPhone portrait and landscape, iPad portrait and landscape, narrow iPad multitasking, light and dark appearance, a populated library with long names, and accessibility Dynamic Type. Review hit areas, wrapping, visible creation paths, actual saved names/content, dismissal of search keyboard and menus, and collection membership. Hardware camera scanning and Apple Pencil still require device validation. Run all Xcode and Maestro jobs sequentially on the Gala Mac with output capture enabled.
