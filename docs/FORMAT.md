# File format

MB Notes keeps your library as ordinary folders and files, so backing up is just copying a folder, and other tools can read your notes without MB Notes.

## Library

The library lives in the app's Documents folder, which the Files app shows as **On My iPhone/iPad › MB Notes › Library**.

```
Library/
  School/                      a folder: any directory
    .folder.json               its color, symbol, and stickers (optional)
    Biology.mbnote/            a note: a directory ending in .mbnote
    Chemistry/                 folders nest
  .Trash/                      Recently Deleted
Packs/                         installed community packs
```

- Copy `Library` to back up everything. Copy it back, or drop `.mbnote` folders into it, to restore.
- Files shows each `.mbnote` as a single document so it can be shared, but it is still a folder underneath.

### .folder.json

```json
{
  "format": "mbnotes.folder/1",
  "id": "8E6B1C4E-…",
  "color": "#8056F6",
  "symbol": "graduationcap.fill",
  "stickers": [{ "id": "…", "sticker": "com.marginallybetter.core/emoji-star", "x": 0.82, "y": 0.3, "scale": 0.9, "rotation": 0.2 }],
  "createdAt": "2026-10-03T20:41:00.000Z"
}
```

Sticker positions are fractions of the folder's width and height. Rotation is in radians.

## Notes (`.mbnote`)

```
Biology.mbnote/
  document.json                metadata, pages, elements, recordings
  ink/<page-id>.drawing        InkDrawingArchive per page, in page coordinates
  recognition/<page-id>.json   handwriting recognized on that page
  media/<uuid>.png             inserted images
  sources/<uuid>.pdf           imported documents that pages draw on
  recordings/<id>.caf          audio (AAC, mono, in a crash-tolerant CAF container; older notes use .m4a)
  recordings/<id>.clear.m4a    optional cleaned-up audio
  recordings/<id>.json         transcript, speakers, filler words
  thumbnail.png                first page or cover, for previews
```

### document.json

```json
{
  "format": "mbnotes.note/1",
  "id": "…",
  "title": "Biology",
  "kind": "notebook",
  "createdAt": "…", "modifiedAt": "…",
  "accentColor": "#F76CA0",
  "cover": { "design": "com.marginallybetter.core/classic", "subtitle": "Fall", "stickers": [] },
  "defaultPaper": { "template": "com.marginallybetter.core/lined", "parameters": {} },
  "pages": [
    {
      "id": "…",
      "size": { "width": 612, "height": 792 },
      "paper": { "template": "com.marginallybetter.core/lined", "parameters": { "spacing": 24 }, "background": null },
      "source": { "file": "sources/….pdf", "pageIndex": 0 },
      "elements": [
        { "id": "…", "kind": "text", "frame": { "x": 72, "y": 72, "width": 300, "height": 40 }, "rotation": 0,
          "text": { "string": "Hello", "fontSize": 17, "color": "#1C1B2E", "alignment": "left" } },
        { "id": "…", "kind": "sticker", "frame": { … }, "rotation": 0.1, "sticker": "com.marginallybetter.core/emoji-star" },
        { "id": "…", "kind": "image", "frame": { … }, "rotation": 0, "image": "media/….png" }
      ],
      "createdAt": "…"
    }
  ],
  "tags": ["Biology & Life Sciences"],
  "recordings": [{ "id": "…", "title": "Lecture 3", "startedAt": "…", "duration": 3012.4,
                   "audioFile": "recordings/<id>.caf", "inProgress": false,
                   "pauses": [{ "start": 600.0, "end": 660.0 }] }],
  "embedded": { "papers": { "<ref>": { … } }, "covers": { … }, "stickers": { … } },
  "extensions": {}
}
```

- **Coordinates** are in points (1/72 inch) with a top-left origin. A US Letter page is 612 × 792.
- **`kind`** is `notebook` (has a cover and usually a title page), `note`, or `document` (imported).
- **Content references** look like `pack-id/item-id`.
- **`embedded`** stores a copy of every paper, cover, and sticker definition the note uses. A shared note renders correctly even where the pack isn't installed.
- **`extensions`** is reserved for tools and future features. Readers must preserve keys they don't understand.
- **`source`** draws a page of an imported PDF under the paper's ink. Imported PowerPoint, Word, Keynote, and OpenDocument files are converted to PDF on import.

### Ink

Each page's ink uses `InkDrawingArchive`, in page coordinates. Every stroke records when it was written, which is how playback syncs ink to recordings. New files start with the UTF-8 bytes `MBNotesInk` followed by a zero byte, then a binary property list containing `version: 2`, `strokeCount`, `monolineIndices`, native PencilKit `drawing` bytes, and a 32-byte SHA-256 `checksum`. Every new drawing uses this envelope, including empty drawings and drawings without monoline strokes. Monoline indices restore that ink type when PencilKit decodes it as pen.

The checksum covers the signature, version, stroke count, index count, each monoline index, native-byte count, and the native bytes, in that order. Each count/index/version is an unsigned 64-bit big-endian integer. Metadata and checksum validate before PencilKit decoding; the decoded stroke count must match. The checksum detects corruption, not the identity of whoever wrote the file.

Document readers also accept existing raw PencilKit data, including genuine empty drawings, and version1 monoline envelopes without a checksum. PencilKit can decode malformed raw bytes as an empty drawing, so legacy decoding cannot guarantee integrity. New private selection clipboards and reusable Elements require version2 integrity archives. These private payload formats were introduced in this unreleased editing pass and have no shipped legacy format to preserve. An object-only selection still carries a valid empty integrity archive.

PencilKit's native format remains Apple's own; MB Notes does not inspect private headers or compare reserialized native bytes. For other platforms, `recognition/*.json` carries the text, and PDF export carries the visual ink. An open, cross-platform stroke format is on the roadmap.

### recognition/<page-id>.json

```json
{ "version": 1, "inkFingerprint": "a1b2…", "recognizedAt": "…",
  "lines": [{ "text": "mitochondria", "confidence": 0.92, "box": { "x": 96, "y": 180, "width": 210, "height": 28 } }] }
```

Exported PDFs draw these lines as invisible text over the ink, so the PDFs are searchable and selectable.

### recordings/<id>.json

```json
{
  "version": 1, "recordingID": "…", "startedAt": "…", "duration": 3012.4,
  "locale": "en_US", "engine": "desertant.voz",
  "segments": [{ "id": "…", "start": 12.3, "end": 18.9, "text": "Today we'll cover…", "speaker": "S1",
                 "words": [{ "text": "Today", "start": 12.3, "end": 12.6 }] }],
  "speakers": [{ "id": "S1", "name": "Professor", "color": "#4C3AD6" }],
  "hiddenSpeakers": ["S2"],
  "fillers": [{ "start": 40.1, "end": 40.5 }],
  "summary": null,
  "isProcessed": true
}
```

Hidden speakers are left out of the transcript view, search, and AI features.

Recordings are listed in `document.json` from the moment they start, with `inProgress: true`, and the audio is written as it is captured. If the app is killed mid-lecture, the next open finds the in-progress entry, reads the duration from the file, and keeps it. `pauses` are wall-clock stretches (seconds after `startedAt`) when recording was paused; ink replay uses them to line up strokes with the audio. `audioFile` is absent in notes made before CAF audio, which means `recordings/<id>.m4a`.

### Sharing

A `.mbnote` is a folder, which AirDrop and Files handle but Mail and Messages cannot attach. Sharing as a file zips the folder into a `.mbnotes` archive (`com.marginallybetter.notes.archive`, conforming to `public.zip-archive`) with the `.mbnote` folder at its top level. Audio is stored uncompressed inside the zip. Opening a `.mbnotes` file unzips it into the library as a new note with a fresh `id`.

## Packs

See [PACKS.md](PACKS.md).

## Versioning

Every JSON file has a `format` or `version` field. Readers ignore unknown fields and fill in defaults for missing ones. A breaking change would bump the number (`mbnotes.note/2`) and ship with a migration.

## Whiteboards

Each immutable whiteboard ink chunk may include `painterOrders`, an array parallel to its stored strokes. Each key contains an unsigned `generation`, a stable UUID `source`, and an integer occurrence `index`. Strokes remain ordered by native creation date first; equal dates use these keys in generation/source/index order. Recoloring, transforms and chunk splits inherit existing keys instead of using a replacement file's random UUID. Newly added strokes receive a generation above current and retained undo/redo metadata, a per-commit source UUID, and their proposed drawing index. The maximum is derived once on opening by streaming manifest and current/undo/redo metadata, then advanced only after a durable commit; viewport edits do not flatten all board metadata to allocate each new generation. An exhausted unsigned generation rejects new ink without trapping or blocking in-place edits.

When present, order metadata must contain exactly `strokeCount` unique keys with nonnegative occurrence indices. Invalid metadata fails decoding; loading a chunk also verifies its actual native stroke count before caching and preserves rejected bytes for recovery. Older packages and journal entries without `painterOrders` remain readable: each stroke uses generation zero, its immutable chunk ID and its stored stroke index. This establishes the existing canonical chunk/local tie order without rewriting old ink files. Chunk keys travel with the existing before/after history records, so Undo, Redo and reopening restore painter order alongside ink. Ordinary native drawing serialization and archive integrity remain unchanged. When editing strokes share the same creation date, random seed and path count, unchanged native occurrences are reserved first; indistinguishable edited occurrences consume their prior published order.


`kind: "whiteboard"` identifies a canvas with no page boundaries. Its optional `whiteboard` object stores `center`, `zoom`, and `chunks`. Each chunk has a UUID, a local `origin`, world-space `bounds`, and a `strokeCount`. Its PencilKit data lives at `ink/<chunk-id>.drawing`. New chunks contain at most 256 strokes. A stroke stays intact when it crosses spatial cells; its bounds allow it to be found from every intersecting viewport.

The editor indexes chunk metadata in 2048-point cells and loads ink near the viewport. The rendering window rebases around the user's position so PencilKit sees small local coordinates even far from the origin. A bounded cache retains at most 32 chunk files and 8192 strokes. Dense visible content still determines the active canvas's working set. The board has no predefined outer edge.

Whiteboards share through the existing `.mbnotes` archive. Paged PDF export applies to paged notes. Whiteboard thumbnails show the area around the saved viewport center.

## Persistent undo and redo

Paged notes keep `history/state.json`, containing a note UUID, initial and current editor snapshots, named edits, and a cursor. Each snapshot stores pages, the default paper, the current page index, and references to immutable ink versions. Ink versions live in `history/ink/<sha256>.drawing`; identical data shares one file.

`InkDrawingArchive` writes the version2 integrity envelope described under Ink above for page ink, immutable history, board chunks and reusable selections. Cleared pages have no ink file; a zero-byte file is corrupt. Document readers retain compatibility with raw PencilKit bytes, including genuine native empty drawings, and version1 monoline envelopes. Private selection and reusable-element payloads require version2. The codec preserves ink types, native paths, pressure, masks, transforms and random seeds. If page ink fails decoding, a fully valid journal may restore its authoritative content. Without a valid journal, opening fails visibly before a blank history baseline or save can replace the original bytes.

The journal is written atomically after each committed edit, before delayed document autosave. Reopening restores its current state and rebuilds both native undo and redo stacks. A checkpoint saved during a stroke or text edit becomes one recovered edit if the process dies before committing it. Undo covers ink, text, elements, page changes, and paper changes. Browsing a note does not discard redo.

Whiteboards keep `history/whiteboard.json`, with the current chunk index and undo/redo changes referencing immutable chunk files. If that path cannot be written, an atomic complete journal is written at package root as `whiteboard-recovery.json`. Journals may include `storageRevision`, a monotonically increasing unsigned integer; older journals without it count as revision zero. Readers select the newest valid slot, preferring the normal history file on a tie. A later successful primary write removes the old recovery file when possible; revision ordering also protects against failed cleanup. A write succeeds only after one slot contains the complete candidate, so its new immutable chunk files can safely remain live. If neither slot can be written, the operation fails and must retain the preceding state.

Closing does not discard history. Both editors retain the most recent 100 edits. Files needed by either stack are kept; unreferenced versions are pruned when closing. History and optional recovery travel inside a note archive along with the other package files.

Whiteboards may also contain an optional `elements` array using the same text, sticker, and image records as pages. Their frames use world coordinates. Older files without this field decode as an empty array. Whiteboard history records optional before/after element lists and a current element snapshot, preserving ink-only journals and allowing text/art undo across restarts.

Whiteboard journals may include `currentEmbedded`, the resource definitions needed by current objects and objects retained by undo/redo. Imported vector sticker definitions and their objects are written in the same atomic journal commit before manifest autosave. Definitions remain available when undo removes their objects so redo can restore them. Older journals without this field use the manifest's existing embedded resources.

## Editable shapes and study tape

Page and whiteboard elements additionally support `kind: "shape"` and `kind: "tape"`. Frames remain page or world points, and `rotation` is radians around the frame center. Older text/sticker/image records remain valid with absent `shape` and `tape` fields.

```json
{
  "id": "<uuid>",
  "kind": "shape",
  "frame": { "x": 40, "y": 60, "width": 180, "height": 100 },
  "rotation": 0,
  "shape": {
    "type": "rectangle",
    "strokeColor": "#4C3AD6",
    "fillColor": "#FFA678",
    "lineWidth": 2,
    "dash": "solid",
    "label": "Review",
    "labelColor": "#1C1B2E",
    "labelSize": 17,
    "isLocked": false
  }
}
```

Shape types are `line`, `arrow`, `rectangle`, `ellipse`, `triangle`, `diamond` and `star`. Open line/arrow shapes ignore fill. Dash is `solid`, `dashed` or `dotted`; gaps scale with line width. Labels wrap within the shape's frame and use system typography. Missing optional style fields decode to the defaults above, except fill defaults to absent and label defaults to empty.

Optional `startAttachment` and `endAttachment` contain `elementID`, `x` and `y`. Their coordinates describe a point within the target's unit frame, and the shared engine helper resolves that point through target movement, resize and rotation. Attachment storage does not itself enable a diagram editing UI.

```json
{
  "id": "<uuid>",
  "kind": "tape",
  "frame": { "x": 40, "y": 200, "width": 180, "height": 32 },
  "rotation": 0,
  "tape": { "color": "#FFA678", "isRevealed": false }
}
```

Tape is a rectangle above page content and handwriting. A covered tape always draws opaque, including a supplied color with an alpha channel. Revealing changes only `isRevealed`; it never removes the underlying content. Native editing retains a light dashed outline for discoverability. Rendered images and PDFs omit that outline when revealed, and include the solid cover when hidden. Interactivity remains in the native note/archive, not exported PDFs. Tape defaults to peach and covered when optional fields are absent.

## Nondestructive image crops and object locks

Image elements may include `imageCrop`. The original `image` media path and bytes remain unchanged. Its `rect` uses normalized source-image coordinates and its optional `polygon` stores freehand vertices in the same coordinates:

```json
{
  "imageCrop": {
    "rect": { "x": 0.1, "y": 0.2, "width": 0.7, "height": 0.5 },
    "polygon": [{ "x": 0.1, "y": 0.2 }, { "x": 0.8, "y": 0.2 }, { "x": 0.5, "y": 0.7 }]
  },
  "isLocked": true
}
```

A valid polygon overrides the rectangular bounds, then masks the source within its bounding rectangle. The result fits the element frame while preserving image proportions. Empty or degenerate polygons use the safe rectangle. Coordinate normalization clamps to the source image; malformed rectangles fall back to the full image. Reset removes `imageCrop`, so no new asset is required. Canvas, thumbnails and PDF share the engine crop renderer.

Every element also supports `isLocked`, defaulting to false when absent. The effective lock includes a shape's existing `shape.isLocked` for compatibility. Locked objects remain selectable; move, pinch, rotate and resize are disabled, resize handles are hidden, and deletion is unavailable until unlocking. Locks and crops travel with undo snapshots and note archives.

## Reusable elements

Named reusable selections live in the app's Documents/Elements directory. Each UUID-named JSON file stores `id`, `name`, `createdAt`, `modifiedAt`, and a versioned `clipboard` containing ink bytes, page elements, image bytes keyed by their original relative paths, and embedded vector sticker resources. Writes and renames replace the JSON atomically. A matching PNG is a regenerable preview, not the original source data.

Regenerable `.metadata/<UUID>.json` sidecars cache list fields with the source file's size and modification time. Missing or stale sidecars are rebuilt from the existing JSON record; the record format remains unchanged. Lists retain metadata, while insertion and rename load and validate the selected clipboard. Damaged source records are retained in `Damaged` for recovery, including body damage discovered on selection.

Quarantine applies to invalid JSON, invalid clipboard content, and record identity mismatches. Filesystem read errors leave the source at its original location and report the error, so restored storage can be retried. A refresh keeps previously loaded rows for temporarily unreadable files alongside healthy rows. Metadata cache failures do not reject a successfully written saved record.

Insertion imports image dependencies under fresh destination media paths and assigns fresh element IDs. Attachment IDs inside a copied diagram are remapped to the copied targets. References to targets outside the saved selection are detached. The source note can move to Trash, and a saved record can be deleted after insertion, without invalidating inserted content. Existing crops remain attached to the copied image; object locks are reset for the new insertion.

The separately enabled UI automation gate uses UITestElements instead of Elements, and only clears it for a fresh isolated launch. Reopening with the existing keep-library argument preserves its saved records for durability checks. Production documents never use this test directory.

## Diagram connector geometry

Line and arrow elements use the same attachment fields described above. Each endpoint can attach to the top, right, bottom or left edge of a closed shape. The shared engine resolver reads one target snapshot and recomputes the connector's center, length and rotation. Stroke padding keeps the rendered endpoint on the target edge. Moving or resizing either target therefore updates the line when the owning model applies the resolver within its edit transaction.

An endpoint whose target is missing or self-referential is detached while its last visible location stays in place. An unattached endpoint retains its position while the attached endpoint moves. Closed shapes and unrelated elements retain their geometry. Undo snapshots store the resulting target and connector changes together.
