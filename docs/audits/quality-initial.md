# Initial quality audit

Audit date: October 6, 2026. This is a source and test review of the existing UX overhaul branch. No new simulator, Xcode or Gala run was performed for this audit. The pass recorded in `docs/TESTING.md` is earlier evidence, not verification of this overhaul.

The existing native UI tests check meaningful outcomes, including paper centers, keyboard dismissal, text wrapping and undo across restart. Preserve them. The biggest coverage gap is that the delivery gate never runs the app on an iPad, although the app supports iPad windows and both orientations. A clean phone screenshot cannot establish iPad usability.

## Delivery gate findings

| Finding | Evidence | Required change |
| --- | --- | --- |
| Only iPhone is tested | `ios-test.sh` chooses the first available simulator whose name starts with `iPhone` | Choose explicit phone and iPad device types. Run the two simulator gates sequentially and delete both on exit. |
| Device size is incidental | The chosen phone depends on installed simulator order | Select a compact supported phone as the phone gate so crowded controls fail consistently. Record the chosen device and runtime with the evidence. |
| Optimized build and reporting are configured correctly | Release, testability, automation and `GalaReportURL` overrides are applied and the built Info.plist is checked | Keep these settings. Review actual report output and screenshot artifacts, since an Info.plist key alone does not prove successful uploads. |
| Xcode and Maestro are already sequential | Maestro starts after `xcodebuild test` exits | Preserve this order on the 8 GB Mac. Also keep phone and iPad runs sequential. |
| UI automation uses a separate library | `AppModel` selects `UITestLibrary`; production Release builds require an explicit Info.plist switch to honor automation arguments | Preserve the isolation and the restart flag. Reset test preferences deliberately as well as library contents. |
| The AI fixture has no readiness check | `Scripts/test_ai_server.py` starts in the background before tests | Wait for the fixture to accept connections and fail with its log if startup fails. Keep a timeout so an occupied port cannot become a confusing AI UI failure. |
| Evidence is not summarized per device | Maestro output is preserved, XCTest screenshots are attachments, but the script has no device comparison summary | Preserve named result bundles and screenshots by device and orientation. Review them after each UX revision. |

## Existing interaction evidence to preserve

`MBNotesUITests/EditorInteractionTests.swift` checks quick creation, typed content, actual undo and redo, saved history after app restart, swipes and slow drag release, real pinch gestures, end-pull page creation, sticker conversion, corner resizing, AI answer insertion and one landscape swipe path. `LibraryInteractionTests.swift` checks long presses, a folder action menu, blank-space creation, whiteboard ink history, and whiteboard text resizing and restart. The four `.maestro` flows cover similar paths through visible actions.

These tests protect recent interaction fixes. Changing control locations must retain stable identifiers where the underlying action is the same. Update gesture coordinates when geometry changes, then keep the resulting state assertions.

## Missing UI coverage

| Area | Current limit | Useful end-to-end outcome |
| --- | --- | --- |
| iPad | No iPad destination in the gate | Create, type, dismiss the keyboard, reopen, switch folders and enter a whiteboard on an iPad. Check full control frames and paper geometry. |
| Landscape | One test rotates and swipes fitted pages | Rotate during text entry. Done stays reachable, the keyboard closes, the same text survives and toolbar edge controls remain inside the window. Repeat for whiteboard. |
| Narrow iPad windows | Adaptive layout is not exercised | In a resized window or split view, open navigation and creation menus without overlapping the canvas. Check that saved text survives width changes. A full-screen iPad alone is insufficient for this claim. |
| Large text | `FolderView` switches to list at accessibility sizes, but no test verifies it | Launch at an accessibility text size and create/open/rename a note using readable, hittable controls. Test settings and editor actions at the same size. |
| Accessibility | There are useful labels on modes, resize handles and images, but no accessibility audit | Run an XCTest accessibility audit on the library and editor. Check selected mode announcements, disabled history controls, descriptive icon labels and non-gesture alternatives. |
| Resize accessibility | Handles have labels but require a pan gesture | Provide and test accessible adjustments or an action menu for resizing if the overhaul changes this interaction. A labeled drag handle alone does not provide a VoiceOver resize action. |
| Search | No UI search path | Type a term from saved note text, open its result and verify the correct page and content. Verify empty results and clearing search. |
| Library lists and sorting | Tests force gallery | Switch to list, choose a sort order, open the intended note and verify the preference survives relaunch. |
| Notebook setup | Quick notes are tested, full notebook creation is not | Choose paper, cover, size and title-page options, create, then reopen and verify the saved selections and actual rendered page. |
| Bulk actions | No UI selection, move or delete verification | Select two notes, move them into a folder, verify their source disappears and destination contains both. Delete one, restore it from Recently Deleted and verify its content. |
| Folder customization | Tests mostly open and cancel menus | Commit a folder rename or appearance change and verify its label and saved metadata after relaunch. |
| Pages and paper | Maestro mostly opens sheets and taps Apply | Change paper, reorder or duplicate pages and reopen. Verify page-specific content, selected paper and paper centers. |
| Stickers and photos | Fire sticker insertion is tested; media persistence is not | Insert, resize, reopen and verify media identity and frame. Test a deterministic bundled photo through the same image insertion path if a system photo picker is impractical. |
| Recording | No UI permission, start, pause, stop or replay tests | Use a controlled recorder dependency for state transitions and persisted recording metadata. Keep a real device check for microphone capture and Apple Pencil replay. |
| Import and export | No UI document or sharing outcome | Import a fixture PDF, verify its actual page and text, export it, and verify the artifact contains expected page count and content. |
| Settings and packs | No UI persistence or error-path tests | Change appearance or a drawing preference and relaunch. Preview and install a fixture pack, then create a page with it. Verify a failed install gives an actionable error. |
| Unclean restart | Existing saved-content tests usually leave the editor before terminating | Type or draw, allow the documented save interval, terminate while the editor is open, then reopen and verify content and history. Also exercise backgrounding with a pending edit. |

Do not attempt to cover all of these with a single long test. For the overhaul, every changed action needs its own outcome assertion or a short related flow. The minimum release gate is one compact phone and one iPad, with landscape text entry and a large-text library path. Extra device work can remain explicit manual evidence when automation cannot reproduce it.

## Architecture and cleanup findings

| File | Lines at audit | Responsibility problem | Practical extraction |
| --- | ---: | --- | --- |
| `MBNotes/Editor/NoteCanvasController.swift` | 1,118 | Page virtualization, zoom and snapping, PencilKit tool focus, keyboard formatting, history gestures, handwriting conversion, replay and drag/drop share one controller | Separate text-input hosting and end-pull behavior first. Move page geometry/navigation calculations to small helpers with existing geometry tests. Keep controller lifecycle and delegate coordination explicit. |
| `MBNotes/Editor/EditorModel.swift` | 755 | Persistence, durable undo, ink ownership, page and element actions, recognition, export and recording all live in one observable object | Separate history/persistence and recognition services. Keep page/element commands grouped in focused files. Preserve a single owner for the note session. |
| `MBNotes/Editor/ElementViews.swift` | 555 | Selection geometry, context menus, art rendering, text transactions and text-format controls share one file | Split art view, text view and format controls. Keep the existing `ElementEditingController` protocol as the shared note/whiteboard boundary. |
| `MBNotes/Library/FolderView.swift` | 482 | Grid/list presentation, search work, selection, menus, import and mutation error handling share one view | Extract a library action coordinator and reusable list/gallery sections. Keep navigation state local to the scene. |
| `Packages/NoteEngine/Sources/NoteEngine/Rendering/TemplateRenderer.swift` | 522 | Many data-driven rendering cases | Split renderer cases by layer type only if this makes behavior easier to find. Do not hard-code core-pack artwork into app views. |

Line counts identify review difficulty, not a reason to invent a framework. A split that leaves one object with every responsibility only hides the original problem. Favor small objects with an explicit owner and a few methods that describe a real task.

### State and persistence risks

`EditorModel` stores a concrete weak `NoteCanvasController`, and model methods call `endTextEditing`, `flushInk`, `shutDown` and replay-related controller behavior. `WhiteboardModel` similarly stores its controller. These dependencies make model behavior rely on live UIKit state. Introduce a small editing-session protocol where both models need only flush/end-editing commands, following the protocol already used for element editing. Do not make the model know keyboard views, tool-picker layout or window geometry.

`EditorModel.close()` starts a detached task that reads and rewrites the note manifest to add inferred tags. A reopened editor or another iPad window can write an older manifest concurrently. This is a concrete lost-update risk. Route the tag result through the note's persistence owner, merge against the latest revision, and reject stale results. Two independent editor windows currently create independent models for the same package URL, so the broader same-note multiwindow write policy also needs definition and a regression test.

`save()` writes the history, manifest and ink synchronously on the main actor. A large note can pause interaction during autosave, especially while serializing ink and thumbnails. Move heavy work behind a persistence service that serializes snapshots and writes in order. Preserve the current recovery contract and verify restart content before changing the save order.

Several user-facing operations silently discard errors through `try?`, including pinning, image-resource storage, recognition writes and PDF export. Core edits should report failure through the existing alert/error mechanism. Optional derived data such as thumbnails or inferred tags can fail quietly if the source note remains safe. State should not pretend an edit succeeded when its write failed.

The app uses global `UserDefaults.standard` throughout views, editor models and recording behavior. Existing UI launch arguments force several preferences, but no shared test configuration defines all relevant settings. Add a small preference wrapper or explicit default set so tests do not inherit incidental settings from previous flows. Avoid a broad dependency injection rewrite during the visual changes.

### What should stay

Keep SwiftUI and UIKit/PencilKit for this overhaul. Replacing the native canvas with React Native would create fresh gesture, Pencil, keyboard, window and accessibility risks while preserving the same document engine underneath. The current package split and data-driven packs are useful boundaries. Keep the brand palette and use native Liquid Glass for system controls, while applying the supplied design guide to remove decorative chrome, redundant labels and crowded panels.

## Recommended work order

1. Record the current library, notebook, editor, whiteboard and settings layouts on phone and iPad. Choose specific changed actions and preserve their test identifiers.
2. Implement library navigation and creation first, then editor action grouping, then whiteboard and secondary sheets. Add outcome tests with each action change.
3. Run one sequential phone/iPad gate and review captured geometry, keyboard and saved-content screenshots. Fix actual failures before changing more UI.
4. Repeat the visual audit against the resulting app. List remaining problems by screen and interaction, not by subjective polish alone.
5. Extract the large responsibilities after the interaction design settles. Use existing model, geometry and persistence tests to preserve behavior.
6. Run the final optimized Gala gate, inspect evidence, then build and privately deliver the resulting IPA. State exactly which device, orientation and accessibility paths passed, and which still need a physical device check.
