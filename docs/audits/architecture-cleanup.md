# Editor architecture cleanup audit

The current overhaul changes are preserved. This audit covers the note and whiteboard models, their canvas controllers and note package persistence. It does not change the UI while the first optimized gate is running.

## Responsibilities to separate

| Owner | Current problem | Proposed boundary |
| --- | --- | --- |
| EditorModel | Stores a concrete canvas controller and reads live view behavior during commands | A weak note-canvas command protocol. UIKit controller remains the owner of responder, viewport and rendering state. |
| WhiteboardModel | Reads the canvas UndoManager to notify PencilKit and stores a concrete controller | A weak whiteboard-canvas command protocol, including a history-notification command. |
| Both canvas controllers | Independently attach, replace and remove text formatting strips | One text-input host that owns the active text view, constraints and strip removal. Controllers retain keyboard geometry calculations. |
| NoteCanvasController | Timed end-pull task, progress badge and add-once state sit beside navigation delegates | An end-pull coordinator owns eligibility, cancellation, progress, badge and one-add-per-drag state. Controller performs the page insertion and pan release. |
| EditorModel | Durable ink versions and undo journal reads/writes are interleaved with live model mutation | A history store owns immutable ink versions, journal IO and snapshot preparation. EditorModel keeps native undo registrations and applies live snapshots. |
| EditorModel | Save serialization, dirty ink tracking, orphan cleanup and thumbnail work are mixed with commands | A persistence owner tracks saved ink and handles ordered package writes. Preserve journal-before-manifest recovery and synchronous close guarantees. |
| EditorModel | Recognition scheduling and source-PDF text caching are part of document commands | Recognition service owns cancellable per-page work. Accept results only when the page and ink fingerprint still match. Source text extraction moves with note context generation. |

These are objects with their own state and explicit owners. Moving all methods to extensions would leave the same responsibilities coupled.

## Inferred tag race

Closing a note starts a detached task that reads and rewrites the whole manifest. The manifest may change between those operations, or another editor can save an older copy afterwards. An inferred topic must never replace newer page content or rename changes.

The safe narrow fix computes topics away from the main actor, then merges only if the package still has the same identity and content revision. The merge runs through a serialized manifest mutation API. Existing tags remain when a later editor saves. Derived tags do not advance the user-content revision. Rejection of stale results is harmless because tags can be inferred at a later close.

The app also supports opening the same note in a second iPad window. Both windows currently create independent models for the same package URL. A shared session owner would change undo and close lifetime behavior, and requires a deliberate policy. Preserve the feature during cleanup and ask the coordinating agent before selecting a new policy. Revision checks for derived tags alone do not solve simultaneous editing in two independent models.

## Checks to preserve

Existing EditorCanvasTests cover page-local ink ownership, virtualization, undo after reorder/delete/restart, pending-stroke recovery, fitted paper above PencilKit, replay and end-pull add-once behavior. WhiteboardTests cover bounded chunks, cross-cell strokes, saved undo, viewport state and text edits. Retain these checks and add specific tests for stale inferred tags and recognition results. The final sequential phone/iPad UI gate remains necessary for strip hit testing, dismissal, pan completion, paper geometry and saved content.

Heavy asynchronous autosave is a separate behavior change. A snapshot queue must keep checkpoint writes durable before reporting an edit committed, drain on background and close, and prevent older writes from replacing newer snapshots. Do not introduce fire-and-forget saving merely to shorten a file.

## Applied cleanup

The coordinating agent approved source changes after the first Gala snapshot finished syncing. The cleanup preserves the uncommitted overhaul and the existing same-note window behavior.

- `CanvasEditingSession.swift` defines the commands note and whiteboard models need. Models no longer store concrete UIKit controllers or reach through to a PencilKit view for history notifications.
- `CanvasTextInputHost.swift` owns the active text formatting strip and its constraints. Both editors keep the strip in their own keyboard and hit-testing hierarchy.
- `EndPullCoordinator.swift` owns the timed badge, cancellation and one-add-per-drag state. `NoteNavigationCoordinator.swift` owns drag anchoring, page snap targets and navigation completion.
- `NotePageViewport.swift` owns page view creation, retention during edits and disposal. `NoteInkCoordinator.swift` owns in-flight strokes, debounce tasks, conversion tasks and shape corrections. Canvas and undo responder types now have their own `NoteInkCanvas.swift` file.
- `NoteHistoryStore.swift` owns immutable ink snapshots and journal IO. `NoteUndoController.swift` owns the native undo manager, published undo state and observer removal when the session closes.
- `NotePersistenceService.swift` owns saved ink comparisons and synchronous package writes. It merges derived tags only if the exact persisted manifest revision is still present, on the main actor with no suspension between revision check and write. Later saves preserve tags already inferred by a closed session.
- `NoteTextService.swift` owns recognition scheduling, conversion geometry and note context. `SourceText.swift` retains the shared PDF text cache used by library search. Recognition results are rejected after session close, page deletion, page-size change or a new ink fingerprint.

The two largest files are approximately 585 lines for `EditorModel.swift` and 674 for `NoteCanvasController.swift`, down from 755 and 1,126. They retain the session command and UIKit lifecycle coordination that other owners call. New service and coordinator files are between 13 and 203 lines. Whiteboard files remain below 330 lines. There is no forced extension split to reach an arbitrary line limit.

`EditorPersistenceTests.swift` adds seven regression tests. They cover a manifest changed during topic inference, a replacement note at the same path, tags retained by an already-open editor's subsequent save, recognition returning after changed ink, deleted pages and session close, and the successful unchanged-ink path.

## Verification and remaining limits

The cleanup agent ran the Swift parser over editor sources and the new test file, checked for stale references to extracted state and reviewed the source changes. No Xcode build, package test or Gala gate was run by this agent. The coordinating agent must run the optimized sequential phone/iPad gate against the final generated project and inspect its screenshots before delivery.

Synchronous journal checkpoints and close/background saves remain in place. Moving this work to asynchronous snapshots is deferred until its durability and queue-draining contract can be tested separately. Optional derived thumbnails, inferred topics and recognition may still fail quietly; their source content remains stored. Existing image insertion and PDF export error handling still need a deliberate user-visible failure flow and end-to-end coverage.

Independent windows editing the same note still own independent models. The tag fix prevents derived background metadata from overwriting newer content; it does not define conflict merging for simultaneous document edits in two windows. No window feature was removed.

## Landscape typing follow-up

The first gate screenshot showed a thin strip of paper between the landscape toolbar and keyboard. The controller cached keyboard overlap using the host's old frame, while SwiftUI also resized the representable for the keyboard. Rotation then fitted the whole paper into that reduced frame. This could reserve the keyboard twice and make typed text too small.

The note and whiteboard hosts now ignore SwiftUI keyboard resizing and let UIKit measure the current keyboard layout guide and actual formatting-strip frame. `CanvasViewportGeometry` reserves their combined obstruction once. Both controllers refresh those measurements during layout. Note rotation preserves the editing zoom and both editors reveal the caret when rotation finishes. Caret padding also fits the remaining typing area, so a fixed 120-point margin cannot displace text from a shorter landscape viewport.

Four geometry regression tests cover the already-resized host, one reservation in a full canvas, restored safe area after typing ends, and caret padding in a short typing viewport. The UI audit agent is adding assertions against actual paper/text intersections above the keyboard. Swift parsing and whitespace checks passed. The next optimized gate must verify the resulting screenshots and interactions; this source fix has not yet been exercised on a simulator by the cleanup agent.

## Whiteboard responder-cycle follow-up

The first optimized gate stalled after tapping Pen in a whiteboard. The sampled process in `/tmp/mbnotes-stalled-sample.txt` placed all 154 main-thread samples in `WhiteboardCanvasRepresentable.updateUIViewController`, `WhiteboardCanvasController.applyMode` and UIKit `becomeFirstResponder`, followed by recursive SwiftUI AttributeGraph updates. `/tmp/mbnotes-first-stalled.png` showed the board still in View mode. This establishes a synchronous responder transition during a SwiftUI representable update as the failure path.

The whiteboard representable now reads an immutable mode, drawing preference, content revision and selection configuration during its update, then queues and coalesces the UIKit apply after that transaction. The controller guards repeated mode application before invoking responder or picker effects and cancels queued apply when closing. UIKit controller references in both observable models are ignored by Observation. Remembering an unchanged whiteboard viewport no longer publishes or rewrites its history; genuine center/zoom changes still persist. Undo-state refresh also avoids equal-value writes.

The note canvas has the same deferred apply entry point to prevent its representable from changing responders or pending scroll inside a SwiftUI update. Four `WhiteboardUpdateTests` cover no observation or history writes for an unchanged viewport, persisted genuine viewport changes, ignored controller attachment, and a Pen request applying only after the current update returns. The existing native whiteboard drawing flow remains the interaction check for a real tap, visible mode transition, ink, undo and restart. Source parsing passed; the next optimized gate must establish runtime success.

## Recognition revision follow-up

The second gate's positive recognition regression returned no result for an unchanged, ink-less page. The stale-result guard compared separately archived `PKDrawing()` values. The source and failure are consistent with empty archives containing a fresh internal identity despite unchanged ink; that interpretation still needs runtime confirmation. The fix uses document edit revisions rather than relying on archive stability.

Async recognition now captures the page's ink revision and accepts its result only if that revision is unchanged, the page and size still exist, the task is active and the session remains open. Duplicate and conversion ink changes use the same revision-incrementing replacement path. Empty ink fingerprints use an empty payload, and the captured cache fingerprint is passed unchanged into the recognition service. The positive regression covers both empty and nonempty drawings; a further regression rejects recognition after ink was removed by conversion. These changes preserve the negative stale-result checks. Parsing and whitespace checks passed; a later gate must run the tests.

## Whiteboard restoration follow-up

The second gate's whiteboard text flow passed typing, selection, resize, undo and redo, then failed to find the saved text after restarting the app. The captured screenshot `20261007T045817.338237Z-screenshot-8c938811.png` showed a blank board. The PID 20284 accessibility log `20261007T045819.320781Z-log-6e521408.log` also contained no text view children in the object layer. These files are in the second gate's Reports directory. That evidence does not establish that the ink canvas hid an otherwise visible text element. Canvas and export layer ordering remains unchanged.

The controller had one restoration hazard. Its initial `setZoomScale` could call the zoom-completion delegate before `move(to:)` read the saved center. That delegate could rebase and persist the starting viewport over the saved state. Initialization now captures both center and zoom before changing UIKit state. Zoom, drag and deceleration completion delegates refuse to persist during that restoration. This addresses the source hazard; the next gate must establish whether it resolves the observed default-zoom restart failure.

The new regression reopens actual saved text at default and nondefault zoom, requires its actual view frame to intersect the viewport, and checks that View/Pen touches reach the canvas while Text touches reach the text view. The existing native restart test still requires the full saved string and resized width after a real app relaunch. Parsing and whitespace checks passed. This agent did not run a simulator or build.

A one-time `Whiteboard` restoration notice records the saved and resulting center/zoom, persisted element count and materialized view count. It excludes text content and helps the next gate distinguish missing data from offscreen restoration.

The third gate reproduced the restoration failure in both default and nondefault zoom tests. At zoom 1, the log reported saved center `(10,-70)` but resulting center `(-3749.5,-5744)`. The resulting Y equals the rebased world origin `-6144` plus half the 800-point viewport. This led to the actual scroll source: constructing `TextElementView` assigns stored attributed text, which sends selection callbacks before the element has a parent. Its unconditional caret reveal converted against a nil parent and sent near-zero coordinates to the whiteboard scroll view as though they were board-local coordinates.

Caret reveals now require the actual first-responder text view and an attached parent. Stored-text selection callbacks therefore cannot move the viewport. The restoration regression also sends a display-only selection callback and reapplies the controller, requiring the restored offset to remain unchanged before its actual text/frame and touch checks. The native whiteboard restart flow retains full saved-string and resized-width assertions. Parsing passed; the next runtime gate must verify this correction. The earlier zoom delegate guard remains useful but did not fix the third gate failure by itself.

## Text palette follow-up

The second gate's color-formatting flow opened the menu but could not find Pink. PID 24752's native app diagnostics exposed only Black through Orange in the open palette. Red, Pink and Brown were missing from the visible row. [Apple documents palette menus as a row of elements](https://developer.apple.com/documentation/uikit/uimenu/options-swift.struct/displayaspalette). The original ten-action palette overflowed that row on the compact iPhone.

The color menu now contains two inline palette rows of five, retaining each action's name, swatch and selection state. The native formatting test requires all ten choices to be hittable, within the app frame and at least 44 points in both dimensions. It captures the open menu, selects Pink, requires dismissal while the keyboard remains, and retains the saved color, alignment and size checks after restart. The next gate must verify UIKit's actual row geometry; no native layout or touch-target result is claimed from parsing alone.

## Paper thumbnail geometry follow-up

The second gate's Cornell page preview truncated its header and gave the cue column the wrong proportion. Page backgrounds were resolving fixed template coordinates against the 240-point thumbnail size. Text elements already scaled from the original page size, so the background and content used different coordinates.

`PageRenderer.drawBackground` now resolves paper layers in the page's actual size, then translates and scales that page into the requested rectangle. Imported PDF pages share that transformation. Full-size rendering keeps an identity scale. Template fields and whiteboard rendering remain unchanged.

The engine's new UIKit pixel tests render the actual bundled Cornell paper at full and thumbnail sizes. They measure the header rule, cue-column position and title extent after normalizing back to page coordinates. A second regression renders an imported PDF at both sizes and checks its colored mark's position and width. These tests are included by the existing NoteEngine test target in the native Gala gate. The existing light Pages flow captures the Cornell page and navigator preview. Source parsing and whitespace checks passed; runtime pixel results await the next gate.

## Whiteboard failed-commit retry follow-up

The final source review found that a failed whiteboard journal write could leave the live chunk state changed while the canvas stayed dirty with its old loaded chunk IDs. A later flush could then append the same pending ink in a second chunk.

Ink commits now build and persist a candidate journal before publishing any change to the live spec, spatial index, revision or history state. Failed candidate writes remove only newly written chunk files and leave the pending drawing and original loaded IDs available for retry. Existing chunks and undo/redo registrations stay intact.

The new native unit regression creates a directory at the actual `history/whiteboard.json` file path to force the atomic journal write to fail. It exercises the canvas's tool/change/end/flush path, requires the failure to be reported, and checks unchanged live state, retained pending ink and cleanup of candidate files. Removing the filesystem fault and flushing again must produce one current chunk and one stroke, a single new ink history entry, saved manifest/journal agreement and the same ink after reopening. The test covers adding the first ink and replacing existing ink, with a saved text annotation in both cases and undo/redo after restart. No source injection hook was added. Parsing and whitespace checks passed; runtime results await a later gate snapshot.

Viewport movement and forced drawing reload also stop when their preliminary flush leaves the canvas dirty. This prevents rebasing an unsaved drawing or replacing it with older saved ink. During the same real filesystem failure, the regression attempts an origin move and triggers a forced reload through an in-progress annotation edit. Both must preserve world origin, loaded IDs and pending drawing. Successful retry and reopening must retain the edited annotation alongside the single ink stroke.

## Import and conversion lifetime follow-up

The final source review also found delayed import/drop callbacks and canceled handwriting conversion could complete after their session had closed or conversion had been turned off. The model now checks its closed state and task cancellation after awaiting document conversion or stroke recognition. Item-provider callbacks retain the canvas weakly and reject shutdown before inserting data or changing the pasteboard. Image insertion rejects a closed model.

The native model regressions use a paused recognizer that returns positive text after cancellation and a paused document converter for closed, canceled and active sessions. Cancellation must preserve original ink in memory and on disk. Closed or canceled imports must leave the package unchanged; the active import must copy the actual PDF bytes and append its source page. A valid late PNG must add neither an object nor a media file to a closed note. The native handwriting-toggle flow turns conversion on and off, draws actual ink and requires it to remain after the conversion delay. The existing iPad drop flow checks the actual saved text and folder location after restart. These additions were made after the third Gala snapshot and await the next runtime gate.


The third audit follow-up adds immediate representable-teardown saves for active text in both editors, idempotent close, and a guard that retains a whiteboard’s stored center and zoom when its controller was never laid out. After the final interaction repairs, EditorModel has 594 lines, NoteCanvasController 744, and WhiteboardCanvasController 436. The controllers retain UIKit lifecycle and delegate coordination; stateful recognition, persistence, history, viewport, ink, text-input hosting and navigation owners are separate files. Focused native model runs verify teardown and IO-failure regressions. Complete release acceptance is recorded in `HANDOFF.md` after the full gate.


## Library toolbar ownership

`FolderView` owns selection, folder mutations and sheet presentation. Selection status is an independent intrinsic-width toolbar label; only its shared background is hidden. Move and Delete keep their enabled-state logic and separate 44-point controls.

`LibraryFolderTitleButton` owns the UIKit folder-title control, intrinsic sizing, Dynamic Type headline, middle truncation and native primary-action menu. It receives four callbacks into the existing folder action owners rather than duplicating mutation logic. Its complete name remains accessible while its visible width is bounded. Automation-only diagnostics read public window hit-test results and record actual touches without changing routing or forwarding events.

The compact folder title scales its headline through UIFontMetrics up to 22 points, preventing vertical clipping inside the 44-point native control. Trait-category changes refresh that font; the complete name remains accessible. The existing largest-text native flow opens School, uses one bottom-edge tap to rename, cancels the actual alert and returns through native Back before its original saved-note checks. This expanded acceptance passed the final full gate on both sizes.

Focused Gala job `20261007T172404Z-21dde8` passed all six native cases across iPhone SE and iPad mini, including the original single bottom-edge interactions, selection-state checks and saved content after restart. Independent review of the actual captures confirms complete selection labels and bounded, unclipped folder titles.

## Final runtime acceptance

The later complete Release gate `20261007T174333Z-df8338` verifies the revisions described above. It passed 188 Xcode cases with one expected phone-only skip and zero failures, the separate 60-test macOS engine run, all six Maestro flows and both current-content PDF checks. This supersedes the earlier entries awaiting runtime validation. Both cursor/disk engine regressions passed for arguments 0 and 1 on iOS; actual UI tests verify active-text teardown, whiteboard preferences, ink/history recovery, imports, cancellation, navigation and saved content after restart.

The complete evidence, exact enumeration and cursor coverage are preserved in `.gala/design/release-final-native-audit/`. Gala delivered build 7 from the unchanged passing source. Only release-report documentation changed after delivery; `HANDOFF.md` records signature, profile and HTTPS verification.
