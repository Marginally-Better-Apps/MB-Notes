# Architecture

MB Notes is built like a game engine with mods. The **engine** knows how to store, draw, import, and export notes. Everything you *see* on a page (papers, covers, stickers, colors, folder icons) is **content** from packs, and the built-in content is just another pack.

```
┌────────────────────────── MBNotes (app) ───────────────────────────┐
│ Library UI · Editor · Recording · Settings · Liquid Glass theme    │
├──────────────── NoteIntelligence ────────────┬──── NoteEngine ─────┤
│ ModelManager (download/delete)               │ Format (Codable)    │
│ TextInsights (Gist, Title)                   │ PackRegistry        │
│ LiveRecorder (Apple SpeechAnalyzer)          │ TemplateRenderer    │
│ RecordingProcessor (Voz, FluidAudio, Uhm,    │ PageRenderer        │
│   Clear)                                     │ PDFExporter         │
│                                            │ DocumentImporter    │
│ AIService (Apple, MLX, OpenAI-compatible)    │ HandwritingRecognizer│
└──────────────────────────────────────────────┴─────────────────────┘
         content: MBNotes/Resources/Packs/core.mbpack + Documents/Packs/*
```

## Packages

### `Packages/NoteEngine`

No UI. Depends only on Apple frameworks and ZIPFoundation.

- `Format/`: the `.mbnote` document model (`NoteManifest`, `PageSpec`, `PageElement`, `Transcript`, `FolderMetadata`). See [FORMAT.md](FORMAT.md).
- `Packs/`: the pack format and `PackRegistry`, which loads, validates, installs, and zips packs. `PackCatalog` is an immutable snapshot used to resolve `pack-id/item-id` references.
- `Rendering/`: `TemplateRenderer` turns layers into Core Graphics drawing, using one code path for the screen, thumbnails, and PDF export. `SVGPath` parses SVG path data. `PageRenderer` composes paper, imported page, elements, and ink.
- `Document/`: `LibraryStore` (folders on disk, plus trash), `NotePackage` (files inside a note), and `NoteFactory` (new notebooks and notes from pack content).
- `Import/`: converts everything to PDF first. PDF is used as is; Office and iWork files go through WebKit; OpenDocument goes ODF → HTML → WebKit; images and text are typeset.
- `Export/`: `PDFExporter` writes vector paper and text, raster ink, and an invisible recognized-text layer.
- `Recognition/`: Vision handwriting recognition per page.

Most of the engine also builds on macOS, so `swift test` runs quickly there.

### `Packages/NoteIntelligence`

On-device models and AI providers. See [MODELS.md](MODELS.md).

### `MBNotes` (the app)

- `Library/`: `NavigationSplitView` with a folder tree in the sidebar, gallery and list layouts, pinning, multi-select, one-tap notes, the notebook flow with live cover previews, the document scanner, Recently Deleted (30 days, restores to the original folder), and search across titles, handwriting, typed text, imported documents, and transcripts, grouped by note.
- `Editor/`: `EditorModel` owns the open note. `NoteCanvasController` owns a zoomable `UIScrollView`. Each visible page has a page-local `PKCanvasView`, a tiled background, and elements below its ink. `PageLayout` supplies geometry and the visible page range. Only visible pages and one neighbor on each side have views; a page being drawn on or edited stays loaded until the interaction ends.
- `Recording/`: `RecordingController` handles live recording and transcription, post-processing, playback with filler skipping, and ink replay.
- `Settings/`: appearance (12 themes with light and dark palettes, System/Light/Dark, icon matching), writing and gesture options, AI, on-device models with download phases and enable switches, packs with install previews, and About.
- `App/`: `AppModel` is shared by every window (library, packs). `SceneModel` is per window (the open note, alerts, imports), so iPad windows show different notes.
- `Shared/Theme.swift`: `AppTheme` defines the palettes and is injected through the environment; `.tint` and `preferredColorScheme` follow it. Keep its cases in sync with `Scripts/render_icon.py` and `project.yml`.

## The canvas

- **Page-local canvases.** Pages flow horizontally or vertically in document coordinates. Ink stays in page coordinates throughout editing, saving, conversion, and recording replay. Scrolling discards offscreen canvases after flushing their edits. The model keeps the drawings, so loading a page again restores its ink.
- **Undo by page ID.** The note owns one history of ink, element, and page changes. Ink undo steps capture a page ID and before/after drawings, so moving pages or discarding their views does not move ink to another page. PencilKit's view-targeted registrations are disabled; a small undo-manager adapter routes its controls to the note history. Tool callbacks commit one ink step, with a short delay for PencilKit's final pressure data. Saving during a stroke copies the latest ink without splitting its undo step.
- **Explicit editing modes.** Documents open in View for reading and navigation. Pen enables PencilKit; fingers draw when Draw with Finger is on and scroll otherwise. That preference defaults to `!UIPencilInteraction.prefersPencilOnlyDrawing`. Text is a separate tool.
- **Page fit.** In horizontal layout, a fitted page stays centered above a docked picker or the default bottom position of a floating picker. PencilKit reports a null obscured frame for movable pickers, so the editor reserves bottom space for that case. Picker visibility changes adjust a fitted page's zoom and keep the current page; a zoom the user chose stays unchanged.
- **Shapes.** `StrokeBeautifier` in NoteEngine fits held strokes using geometry. Snapping is a separate undo step that restores the raw stroke. Arrowhead merging is restricted to strokes on the same page.
- **Ink replay.** Every `PKStroke` stores its creation date. During playback, strokes written after the current audio time fade, and tapping a stroke jumps the audio to when you wrote it.

`CanvasInkReplacement` owns processed drawing assignment in both editors. It resets the public PencilKit gesture and responder session only after input finishes. Active tool and drawing-recognizer states prevent that session reset during a stroke. Nested synchronous replacements retain their latest requested drawing, and focus returns only while the editor permits ink input.

For paged notes, an inactive authoritative `reloadInk` also replaces just the page's `NoteCanvas`. The existing page, background, text, objects, selection overlay and viewport remain mounted. The old delegate, controller and picker observation detach before responder teardown. The new canvas receives authoritative model ink and the current tool/mode before observing callbacks. Canvas delegates reject obsolete instance identities. Active reloads keep the existing in-place assignment behavior. Focused phone runs pass repeated native scratch removal, Undo, following ordinary strokes and saved reopening. The complete iPhone/iPad shipping gate still checks this lifecycle behavior alongside the other editor interactions.

## Saving

Edits mark the note dirty, and a save runs after 1.2 seconds of quiet, when the app goes to the background, and when the note closes. Saves write `document.json` atomically, rewrite only the ink files that changed, and refresh the template snapshots in `embedded`. Handwriting recognition runs 3 seconds after a page's ink stops changing.

`InkDrawingArchive` owns the drawing serialization used by page files, whiteboard chunks, history, clipboards and saved Elements. Its version2 envelope carries an expected stroke count, monoline indices and a SHA-256 checksum over metadata and native bytes. Legacy document reads accept raw PencilKit data and version1 monoline envelopes. `CanvasSelectionClipboard.validatedDrawing()` requests `requiringIntegrity: true`, which rejects raw/version1 payloads and verifies version2 checksums before PencilKit decoding or media imports. Private clipboard and Elements formats are new in this unreleased pass, so this strict boundary does not reject any shipped private format. Public document compatibility stays separate from private import validation.

Recognition cache fingerprints use `InkRecognitionFingerprint` in NoteEngine. It hashes public visible stroke order, ink type/color, path attributes, transforms, render bounds, masks and seeds, rather than opaque drawing archive bytes. Drawing identity and creation timestamps do not affect the hash. Coordinates and sizes use a 1/64-point grid, ordinary scalar attributes use a 1/4096 grid, and transform matrix coefficients use a 1/16777216 grid. Changes below those resolutions may reuse recognition; the point grid is much smaller than the recognition renderer's maximum 3 pixels per point. SHA-256 streams through a 64 KiB buffer instead of allocating serialized copies of all points. The `ink5:` version prefix refreshes byte-based caches and earlier `ink1:`/`ink2:`/`ink3:`/`ink4:` results after recognition gained independent raster readings and clipped coordinate boxes. Actual moved/recolored/erased/thickened content invalidates recognition and its coordinate boxes.

Editing uses the separate `InkContentEquality` comparison. It checks every public stroke attribute exactly, including invisible strokes, ordering, creation dates, masks and subpixel path values. This accepts rebuilt native drawings with unchanged content while rejecting stale selected indices. `CanvasSelectionStrokeMapping` remaps selected strokes after publication changes their order and clears a selection whose identity cannot be established. Whiteboard publication can also normalize native color precision during serialization. Its one-use receipt binds the exact submitted drawing and authoritative readback to durable painter-order keys, the storage revision and world origin. Remapping accepts only that verified publication; external edits still require exact content equality. Neither path uses the quantized recognition cache key or opaque drawing-wrapper equality.

## Building

```sh
xcodegen generate
open MBNotes.xcodeproj
```

Or use [Gala Engine](https://github.com/Shlok-Bhakta/Gala-Engine) with the recipes at the repository root:

```sh
gala test --host local     # Release XCTest and Maestro, sequentially on phone and iPad
gala build --host local    # unsigned Release IPA
gala deliver --host local  # gate, build, sign, and private install link
```

## Whiteboard and durable history

`WhiteboardSpatialIndex` in NoteEngine indexes small ink chunks by world bounds. `WhiteboardModel` owns their files and persistent history; `WhiteboardCanvasController` presents an 8192-point rendering window, loads nearby chunks, and rebases without moving the user's world position. Chunk ink uses local coordinates and is written before its metadata becomes visible. Remote ink stays on disk. Whiteboards support PencilKit drawing, text, stickers, object selection and arrangement, persistent viewport, Undo/Redo, and archive sharing. Paged notes retain their papers, document imports, images, recordings, AI and PDF exports.

`NoteUndoJournal` stores paged edit snapshots and content-addressed ink versions. `EditorModel` recreates native UndoManager commands from the saved cursor, including redo entries. The journal is authoritative for edit recovery when document autosave lags behind a committed change. Save checkpoints also cover interrupted typing and ink. Whiteboard history records chunk changes, keeping its undo stack independent of canvas views and raw ink memory.

Paper backgrounds render as complete bounded images rather than CATiledLayer tiles, eliminating the square fade-in during page swipes. Horizontal paging uses full viewport coordinates and a drag-start page, avoiding mid-swipe changes to its snap target. Overscrolling the last page by 48 screen points and holding for 500 milliseconds inserts one page per drag. The original pan is cancelled before navigating onto that new page. Slow releases turn a page after a deliberate 15 percent viewport movement, and settle after UIKit finishes drag bookkeeping. Multi-finger tap history yields to pinch and pan; hold-to-repeat history gestures are removed because they conflict with pinch startup. Zoomed-in pages retain free panning.

The editor is a standard full-screen presentation. Each opening has a new session identity; its model loads once for that presentation. Close requests match that identity, and the dismissal callback refreshes the library without clearing a newer opening. A deliberate downward drag in dedicated blank tool-strip space uses the same close/save path as Back. The recognizer stays off the canvas and buttons, and is present in both the single-row and narrow two-row layouts.

Text formatting controls are mounted in the canvas controller's view above its keyboard layout guide. They stay outside the zoomed page hierarchy and share the editor's touch coordinates. Done commits the current text transaction, dismisses the keyboard, removes the strip, and returns to View mode. The top tool strip labels View, Pen, Text and Select, then exposes document actions. It uses two rows when needed on a narrow screen. A measured 44-point header preserves Back, title, Undo, Redo and More on both note types in portrait and landscape; the mode/document strip collapses during compact-landscape typing. Native menu source controls stay mounted when keyboard visibility changes.

The note controller handles paste through the responder chain but refuses first-responder status. Text views and the ink canvas own input focus. The note ink canvas supplies a stable empty input view so native menu restoration does not replace its pen palette with a text keyboard. Text views and modal text fields retain their normal system keyboard. Native Paste routing and software-keyboard dismissal during menu opening have separate regression checks.


## Editor responsibilities

The SwiftUI entry view loads a document session and routes to the paged or infinite canvas. EditorContent and WhiteboardEditorView own visible navigation and presentation. Weak NoteCanvasSession and WhiteboardCanvasSession interfaces keep models independent of UIKit view ownership. Representable dismantle closes a session, including the last active text edit, and close is idempotent.

NoteHistoryStore, NoteUndoCoordinator and NotePersistenceService own durable snapshots, native history commands and serialized derived metadata. NoteInkCoordinator handles page drawing transactions and recognition cancellation; NotePageViewport retains visible and actively edited pages; NoteNavigationCoordinator owns paging and gesture settling. CanvasTextInputHost mounts formatting above the keyboard. Text, formatting and artwork views have separate owners. Delayed import and recognition completions validate the session and source revision before mutating a document.

WhiteboardJournalStore writes a complete journal atomically to the normal history location or a package-root recovery location. Reads choose the newest valid storage revision. Ink files precede journal publication; failed commits keep pending ink retryable, and Undo/Redo publish only after their candidate history is durable. See FORMAT.md for compatibility and total-storage-failure limits.

Library creation, mutations, collection definitions and search indexing have separate owners. Search includes folders, paged content and whiteboard text, cancels superseded work and dismisses before opening its result. Gallery and list selection share normalized operations across parent folders.

Transcripts and AI share the existing EditorSheet coordinator with page, paper, sticker and conversion tools. Their content opens in a NavigationStack sheet on both devices. The closed panel no longer installs an adaptive split-view wrapper around the note canvas. The document loader retains one model for each presentation, and AI request cancellation remains tied to panel disappearance.

Blank Text-mode touches fall through the transparent ink canvas to the element layer. Existing text/object hits retain their editor view, and Pen, View and Select keep their original input paths. This keeps PencilKit tiled input recognizers out of text placement without disabling rendered ink or document navigation.

## Drawing and mixed editing

WritingToolSettings owns the persisted pen, pencil, highlighter, eraser, gesture and favorite settings shared by notes and boards. WritingToolCoordinator connects that configuration to a native PencilKit picker and the loaded canvases. Standard items retain PencilKit's default identifiers so native color and width updates can locate them. Modal focus suspends picker adoption; the coordinator restores the app configuration before and after UIKit restores the canvas responder, then resumes native user choices. WritingStrokeProcessor applies optional smoothing, line patterns, straight highlighting, scratch erasing and protected-ink restoration within the original drawing transaction.

Filtered erasing uses `InkEraserMerge` to retain protected strokes in their original painter slots. Its native-edited occurrence matching permits mask changes only at this boundary; ordinary editing equality remains exact. Handwriting conversion removes exact stroke occurrences with multiplicity, then validates cancellation, document lifetime, page size and ink revision before publishing recognized text.

Recognition rasterization renders native ink once, then derives a primary 96-pixel median stroke height and up to two independent 72- and 108-pixel alternatives. Fully masked strokes and heights below eight page points do not affect that median. Ordinary writing of 24 points or smaller keeps its existing three pixels per point and needs one request. The full image stays within 2400 pixels. Equal target scales and equal raster dimensions do not cast duplicate votes. Requests run sequentially, checking cancellation between readings. Spatially unambiguous matching lines need two agreeing readings to replace the primary observation; an unresolved or empty primary keeps its result. The winning original observation retains its text, confidence and box without vocabulary hints. Stroke height drives sizing rather than paragraph height. All boxes map through the same padded page bounds after clipping Vision's normalized coordinates to the actual image. Dimensions are measured from clipped normalized extents before adding the page origin, preserving them when the ink moves. Nonfinite or nonintersecting observations are discarded. Stored ink is unchanged.

`CanvasPanGestureRecognizer` records the accepted first touch and actual single-touch release before UIKit processes them. Object and mixed-selection movement and resizing use that terminal location when committing; any multi-touch sequence or window mismatch retains the ordinary recognizer path. Outside Pen, the page ink canvas forwards object hits and leaves blank-paper touches to the document scroll view. Tape keeps its separate layer above ink.

CanvasSelectionCoordinator owns mixed ink/object selection, transforms, clipboard transfers and saved-element capture. NoteCanvasSelection and WhiteboardCanvasSelection adapt the same commands to their document models. SelectionRegion and InkEditing in NoteEngine perform the geometry and preserve PencilKit stroke data. Clipboard decoding validates the complete selection before importing referenced media; failed insertion removes only the dependencies created by that attempt. Selection publication captures its owned stroke indices and object IDs before invoking the host. Synchronous view refreshes defer validation of the old snapshot until authoritative publication returns; explicit tool exit remains final. Subsequent external changes still require exact public content equality. Cleared selections reset both visible bounds and accessibility counts.

SavedElementStore writes named personal selections atomically, with their image dependencies and rendered previews. Lists retain lightweight summaries and use regenerable metadata sidecars keyed by source size and modification time; insertion and rename load and validate only the selected clipboard. Invalid JSON, clipboard content, or record identities move to a retained damaged-record directory while healthy records remain usable. Filesystem read errors keep the original source location and existing rows available for Retry. Cache or preview failures leave the durable source record intact.

ImageCropRenderer, RichTextRenderer and ShapeRenderer provide the same content geometry for native views and exports. Diagram connections resolve against one element snapshot after each committed transform and history restoration.

Note history records and cursor changes persist before publication. A rejected record restores its prior visible content and leaves native Undo/Redo unchanged. Board object commands first flush pending ink, then publish a complete candidate journal; failure in both journal locations preserves the prior objects and keeps the ink retryable.

LaserPointerCoordinator displays transient points without touching document history. ZoomWritingCoordinator magnifies the existing scroll view and canvas, preserving its normal ink ownership. Auto Advance and return-line height persist independently of document history. CanvasEyedropperCoordinator samples the rendered viewport after hiding its own controls, then applies the confirmed color to the shared writing settings.

`NativeColorPickerRow` shares labeled color controls across writing, shapes, tape and mixed selection. Its UIKit presenter owns a full-screen `UIColorPickerViewController`, preserves each form's draft binding and returns to that form through the native close action. The real native HEX, rendered-color and reopening interaction tests remain required.
