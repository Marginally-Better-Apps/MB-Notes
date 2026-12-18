# Interaction regression tests

The gate first runs `swift test` for NoteEngine with two build jobs and retains `engine-test.log`. Engine, Xcode and Maestro stages run sequentially; any failed stage prevents delivery.

Native ink/archive checks run in the bundled iOS `NoteEngineTests` target, including both device sizes in focused editing validation. The bare macOS SwiftPM helper has no bundle identity and PencilKit's replica preferences trap when creating a drawing there. Portable geometry, format, history and list-editing tests still run through `swift test`; native ink behavior is verified by actual PencilKit drawings and saved-content UI interactions in Xcode.

`gala deliver --host local` runs `ios-test.sh` before producing an IPA. The gate builds an optimized Release app with testability enabled and Gala output capture active. It runs the full XCTest suite followed by all Maestro flows on a compact iPhone simulator. It then reuses the compiled test products for the UX and editing interaction suites on an iPad, followed by the focused Maestro UX flow. Each simulator is shut down and deleted before the next one starts. Failed interaction, PDF or Maestro checks are retained while the gate continues to collect iPad diagnostics; every failed check still prevents delivery. A compilation or test-runner failure with no completed tests aborts immediately so the gate cannot test stale binaries.

`Scripts/gate_simulators.py` chooses the phone and iPad from the supported device types of installed iOS 26 or newer runtimes, then the gate creates temporary devices. It prefers the 375 by 667 point iPhone SE third generation, followed by the mini phones, rather than depending on which simulators already exist. The gate records the chosen names and runtime identifiers in `devices.json`. Xcode and Maestro always run sequentially on the 8 GB build Mac.

The test build has `MBNOTES_UI_AUTOMATION=YES`; `-uiTesting` selects an isolated library and resets it. `-uiTestingKeepLibrary` preserves that library for restart tests. A normal device build has automation disabled. Tests never reset the user's real library.

| Interaction | Coverage |
| --- | --- |
| Create note, long press, Rename and Cancel | Native UI test and Maestro |
| One-tap note creation across three app launches | Native UI test, retains the library screenshot before each tap |
| Compact toolbar edge controls | Native UI test, asserts every control is hittable and its full frame is on screen; Maestro screenshots |
| Type, accessible Done, undo, redo, close and restart | Native UI test and Maestro |
| Horizontal flicks and slow drag release | Native UI test, asserts actual paper center within two points |
| Pinch zoom in and out | Native multi-touch UI test, checks text and redo availability |
| Pull past the last page and hold | Native UI test, checks exactly one added page, its center, undo and redo |
| Fire sticker, whole-page conversion, live conversion toggle and keyboard dismissal | Native UI test and Maestro |
| Blank-space creation and folder title menu | Native UI tests on phone and iPad click the vertical note, notebook, board and folder commands, verify their correct editors/forms, dismiss without moving items, and reopen the named folder after restart; double-tap creation checks saved text |
| Duplicate note | Native UI test and Maestro |
| Whiteboard ink, undo, reopen, redo and return to origin | Native UI test and Maestro |
| Pages and Paper sheets | Maestro |
| Fit Page, actual paper center and closed menu | Native UI test and Maestro |
| Page-ID ink ownership, text transactions and durable history recovery | App model tests |
| Whiteboard chunks, spatial queries, bounded caches and durable history | Engine and app model tests |
| Visible creation menu for notebook, whiteboard and folder | Native UX test and Maestro; verifies created items and reopened whiteboard text |
| All Notes includes content inside folders | Native UX test opens the seeded nested notebook |
| List selection of notes and folders | Native UX test verifies selection without navigation, single-line status and nonoverlapping 44-point actions, clears all items and checks disabled actions, then opens actual saved content after Done |
| Recents rename | Native UX test commits the rename, opens unchanged text and verifies the new title after restart |
| Current-folder rename and move | Native UX test checks the full accessible title, navigation spacing and a single bottom-edge menu tap, then moves the folder and opens its content at the new path after restart |
| Mixed-parent selection move | Native UX test consolidates notes from root and School into one folder and opens unchanged text |
| Search folders and saved note text | Native UX test opens the resulting folder or actual matching note content |
| Editor and whiteboard rotation during typing | Native UX tests require at least 60 points of visible paper/canvas on phone and 120 on iPad above the actual keyboard/format controls, with the text box visibly intersecting that area; then check actual keyboard dismissal and retained text |
| Drawing tools, history and More in both orientations | Native UX test reads the actual canvas stroke count through draw, undo, redo and restart; captures the rendered ink |
| Text color, size and alignment | Native UX test changes the controls, checks rendered text geometry and verifies the saved settings after restart |
| Duplicate, arrange and delete selected objects through More | Native UX tests verify actual sticker count, restore deletion with Undo and reopen the changed note or whiteboard |
| Pages Reorder and separate Done | Native UX test verifies the reorder state and moves a text-bearing page to its new index |
| Page direction and Share through More | Native UX test changes to Continuous, verifies page geometry after reopening and opens the actual sharing formats |
| AI setup and empty recordings inspector | Native UX test opens AI settings and closes both presentations back to unchanged note content |
| Accessibility text sizes | Native UX test opens the folder menu at its bottom edge, checks Rename/Cancel and native Back at the largest text setting, then verifies readable list fallback and actual saved text |
| Light appearance | Native UX test captures populated library and sidebar in both orientations, typed paper, Pages and visible Settings entry |
| Populated sidebar folder deletion | Native UX test verifies confirmation, cancels and opens the preserved notebook |
| iPad sidebar drag | Native UX test drops a note on School, opens its saved text and checks the new folder location after restart; skipped explicitly on phone |
| Pack-link validation | Native UX test enters an invalid HTTP link, checks the error and retained field, then cancels |
| AI request lifetime and Stop | Native UX test consumes an actual delayed provider stream, closes the inspector and verifies network cancellation; it also verifies Stop retains the partial answer and the original note survives restart |
| Remote AI settings | Native UX test loads fixture models and checks the real provider's connection-test response |
| PDF sharing from the current editor | Native UX test opens the system Share sheet; the gate reads its actual exported PDF with PDFKit and verifies one page containing the current typed fixture text |

The Goodnotes editing expansion adds the following native regression cases. These cases are included in the phone suite and explicitly selected for the iPad gate. Their presence is not a release-pass claim; retained gate results provide that evidence.

| Interaction | Result checked |
| --- | --- |
| Pen styles, pencil, highlighter, colors and widths | Actual PencilKit ink types, HEX and native ColorPicker colors, path geometry and saved strokes after restart |
| Dashed/dotted ink, straight highlighting and ruler | Saved stroke fragments and constrained line geometry |
| Eraser precision, bitmap and whole-stroke modes | Actual masks or removed strokes, Undo, protected ink filters and return to the previous pen |
| Scratch erasing and circle selection | Dense scratch removal, ordinary writing preservation, discarded selection loop and shared Undo |
| Writing favorites and invalid HEX correction | Preset order/values after restart; invalid text stays editable and a corrected color reaches actual ink |
| Laser pointer and zoom writing on notes and boards | Transient pointer points without saved ink; writing uses the existing canvas, region resizing, persisted return height, exact line advancement and viewport restoration |
| Clear Page and Clear Visible Area | Cancel preserves content; confirmation changes ink/objects, Undo/Redo and reopening agree |
| Mixed rectangle/freehand selection | Actual selected ink/objects, filters, transforms, clipboard copy/cut/paste, selected-ink conversion and durable Undo |
| Shape styles, locks and diagram attachments | Rendered geometry, blocked editing of locked objects, endpoints after moving/resizing their target, distinct duplicate-label targets, group attachment remapping and external detachment with saved history |
| Study tape | Insertion Cancel and native color selection, opaque cover over real answer ink, reveal state, Undo and reopening |
| Rectangle/freehand image crop | Four-color source pixels, nondestructive Cancel/Reset/Apply, mask geometry and saved reopening |
| Personal saved elements | Named mixed selection, actual preview, rename/delete, second-note insertion and image independence from the source; real transient read outage, Home/activate recovery, native Retry and original-byte retention |
| Eyedropper | Actual image pixel color, confirmed writing color, real stroke and restart |
| Selected-character formatting and lists | Native text ranges, style/default persistence, list continuation and keyboard dismissal |
| Ink editing safety | Exact untouched transformed duplicates during selected conversion, actual automatic conversion preserving earlier ink, delayed recognition rejection, tied-date protected/editable painter order verified from native overlap pixels, Undo/Redo and saved reopening |
| Find, bookmarks, outlines and page rotation | Typed/recognized/PDF search hits, page navigation and rotated paper/ink/text after Undo and restart |
| Rejected history or media writes | Real filesystem failures display errors, preserve visible content and leave no phantom Undo or stale saved element |

`Scripts/test_editing.sh` is a focused diagnostic recipe run with `gala exec --host local --json -- 'bash Scripts/test_editing.sh'`. It creates a temporary compact phone and iPad sequentially, captures optimized app output, and exports native result bundles and attachments. Optional arguments select exact XCTest suites or methods. This diagnostic run does not replace `ios-test.sh` or its Maestro, export and release checks. Native multipoint drawing helpers exist only in the UI test target; the shipping app uses public UIKit and PencilKit APIs.

The handwriting-conversion tests additionally opt into `-captureHandwritingRecognition`. Only an automation build launched with `-uiTesting` and this argument captures the native base raster and each independent image sent to Vision, with at most 48 images per process and 64 retained files. Filenames identify the base or reading index; numeric recognition traces allow at most 64 records per process. Both recipes copy these files into each device's `RecognitionImages` evidence directory before deleting their owned simulator. The same triple opt-in enables at most 32 numeric history traces per editor, covering action entry, durable cursor movement and restored stroke/object counts without text or paths. Recognition output and commit checks remain required; the diagnostic flag does not change recognition or history behavior.

Maestro flows live in `.maestro/`. Native UI tests live in `MBNotesUITests/`. `UXOverhaulTests` covers navigation, creation, orientation, keyboard and drawing behavior. `UXFeatureInteractionTests` covers search, folder mutations, selected objects, pages, inspector and durable formatting. Both run on phone and iPad, with shared launch and screenshot helpers in `UIInteractionTestCase`. Real pinches use XCUITest because the Maestro commands available here do not synthesize that multi-touch gesture. Each test opens the app and acts through its UI; geometry/model tests provide additional checks.

The gate passes `.maestro/config.yaml` explicitly to both Maestro invocations. Its `platform.ios.snapshotKeyHonorModalViews: false` setting exposes native modal content that the default iOS 26 snapshot omitted despite a visibly open sheet. See the [Maestro workspace reference](https://docs.maestro.dev/reference/workspace-configuration). Sticker choices have content-reference identifiers so a result cannot be confused with the search field containing the same word. The flow still requires the inserted sticker, conversion result, keyboard/menu dismissal, and subsequent page and paper actions.

Background creation tests scope each command to the native Create sheet, select its unique identifier and resolve the native bridge's nested button wrappers with `.firstMatch`. This excludes similarly named sidebar and toolbar actions. Popover dismissal uses actual blank space measured before presentation, checks that it is inside the library window and outside the sheet's actual frame, and verifies the library layout and saved content. An obscured library element's AX hit point is not a valid outside-dismissal target. The detector disables both window recognizers before opening the menu; eligibility changes also cancel already accepted gestures when a modal takes ownership.

Every gate writes an `UIEvidence-<timestamp>-<pid>` directory under `GALA_ARTIFACT_DIR`, so Gala returns the artifacts to the client. It contains device choices, full `.xcresult` bundles, exported native screenshot attachments and test summaries for each device, Xcode logs, Maestro screenshots and results, and `gate-summary.json` with the final exit status and failed stages. Screenshot export also runs after a failed test. Review the actual paper, text and ink screenshots after each UI revision. A counter or a hittable button alone does not establish correctness.

After each device's XCTest suite finishes, `Scripts/verify_shared_pdf.swift` reads `Share verification note.pdf` from that app's temporary directory. It requires exactly one page containing `Unsaved share fixture`, then retains the PDF, extracted text and verification JSON under the device's `SharedPDF` directory. This runs before Maestro resets the test library and after the Xcode process ends.

`Scripts/test_ai_server.py` provides a deterministic streaming AI response on port 18766 and a local Gala report receiver on port 8765. The gate checks both health endpoints before launching tests. The optimized app uploads captured output and delayed launch screenshots to `Reports`; the gate requires both log and PNG uploads and writes their counts to `Reports/summary.json`. This verifies the reporter sends data, in addition to checking its built Info.plist settings.

The simulator does not prove Apple Pencil hardware behavior, camera scanning, microphone quality, physical-device memory pressure, or subjective gesture feel. Those need a device check. A full-screen iPad run does not cover split view or multiwindow editing. Large-text coverage does not replace a VoiceOver session or an accessibility audit. Add a UI interaction test with every new user action and check its outcome, not just whether its button exists.

Final overhaul acceptance: Gala gate `20261007T174333Z-df8338` passed 188 Xcode cases, one expected iPad-only case skipped on phone, and zero failures. The separate macOS engine run passed 60 tests. All six Maestro flows and both actual PDF content checks passed; Gala capture recorded 119 screenshots, 5712 log uploads and zero crashes. Evidence is preserved in `.gala/design/release-final-native-audit/`, including complete bundles, diagnostics, 157 native PNGs, exact case counts and both new iOS cursor regression arguments. Independent final review covered 44 screenshots across both sizes. Build 7 delivery `20261007T192331Z-9b0b45` reused this gate with unchanged source; signed package and HTTPS verification are in `.gala/design/release-build-7/`.

Historical evidence before this overhaul: Gala build 5 on October 5 passed 86 tests covering 89 cases with no failures or skips, plus the four Maestro flows then present. That result does not verify the current redesign.

The format strip is hosted in the canvas controller above its keyboard layout guide; Done must be hittable and the keyboard must disappear after the actual tap. Test compilation caching is disabled to avoid cold CAS write stalls on the build Mac.

Captured output is bounded to 12 GiB of log uploads per gate, with actual captured bytes recorded in the report summary. A repeated AttributeGraph cycle retains a diagnostic excerpt and fails the gate; crash uploads and capture overflow also fail it. Native UI tests have a 600-second per-test limit so an unresponsive application cannot hold the gate indefinitely. The first October 6 audit run was stopped after its whiteboard responder loop was confirmed by a process sample; it is failure evidence, not release acceptance.

The second phone audit reached the original 100 MiB log bound during normal XCTest accessibility tracing without a canvas cycle. That diagnostic revision reserved 512 MiB; overflow, repeated canvas cycles and crashes still fail acceptance. Screenshots and xcresult diagnostics remain retained independently of that bound.

The third native phone sweep produced more than 260 MiB of actual accessibility tracing before Maestro or the iPad suite started. That revision reserved 4 GiB of captured logs. The Goodnotes expansion later captured 541 MiB in fifteen phone scenarios alone, so that revision reserved 8 GiB. The current full gate contains 237 native UI cases after adding direct text-width gesture coverage on both sizes. Actual editing samples project about 6–9 GiB before overhead, so it now reserves a bounded 12 GiB. Repeated AttributeGraph cycles, crashes and overflow still fail the gate; control waits and saved-state assertions remain unchanged.

`EditorMenuFocusTests` finishes real typing, draws ink, and checks the actual keyboard stays dismissed at every More, Writing and Lasso menu level. It then copies and pastes mixed text/ink, checks the exact content and paths, and repeats those checks after process restart. The model fixture also routes a nil-target native Paste command from the focused canvas through the controller.

The menu-focus regression uses standard single XCUITest taps for native popup rows and the native Done toolbar action, matching the existing selection-popup helper. Ordinary editor controls retain the 100 ms contact described below. Native32 and native33 exposed intermittent action delivery with 100 ms popup contacts; native34 passed the full iPad scenario with standard taps and unchanged production code. No action retries or resulting-state checks were removed. Kept attachments show the actual pen palette, open Lasso menu, pasted content and post-restart content.

`-captureKeyboardResponder`, together with the automation build flag and `-uiTesting`, enables bounded public keyboard-notification responder diagnostics and fixed sheet-action markers. Each channel records at most 32 events. They contain only responder classes, input capabilities, geometry and fixed event names; normal app sessions do not register the observers or emit these records.

Read-only object checks measure full containment inside visible paper and sample exact expected colors from the composited app screenshot. They require dismissed keyboards, menus and alerts. View mode intentionally disables editing touches, so object visibility must not be inferred from `isHittable`.


XCTest may shut down its simulator at suite completion. PDF verification boots the same owned simulator and waits for boot before looking up its data container. It then checks the actual export before any Maestro launch can reset the library. A missing or invalid file still fails the gate.


CanvasFirstUseTests runs before the other UI suites. It taps Text once and waits up to five seconds for its selected state, then uses the original single canvas tap point. It first verifies that point is inside rendered paper, then requires exactly one text box and its keyboard without a retry. It types and reopens the exact saved text. This checks the first editor on a fresh app rather than relying only on later warmed-up flows.

Fresh simulator keyboards can present Apple's QuickPath introduction with a Continue button instead of letter keys. The test acknowledges that exact visible prompt once, then verifies that it disappeared and real keyboard keys appeared before typing. The contact is anchored to the active input so an expected Rename alert remains owned. Retained captures show the prompt and the normal keyboard after Continue. This is system onboarding setup, not a retry of a failed application action or a change to software-keyboard preferences. Native40's centered Done contact produced no callback while the introduction was still visible; that observation does not prove the platform's interception mechanism.


The whiteboard preference/restart flow deliberately obstructs its normal history location with a real file. The obstruction requires both UI-testing flags, an automation-enabled app, and an isolated UITestLibrary package. Actual draw, Undo/Redo, Back, reopen and restart then exercise the complete recovery journal; normal whiteboard flows continue to exercise primary history.

Interactive dismissal starts from measured empty tool-strip space below the editor header and above the canvas. A top navigation drag can move an iPadOS window instead of dismissing an editor. Editor presentation uses the standard full-screen transition and a tool-strip dismissal gesture; it does not install a zoom-transition recognizer over text input. The test excludes every visible control from its start point, then requires editor removal and exact saved content after reopen and process restart.

Notes and whiteboards start in View mode on both device sizes; Pen is an explicit choice. Editors handle a deliberate downward drag in blank tool-strip space on both device sizes, including the narrow two-row layout. The gesture needs at least 120 points of downward movement and twice as much vertical as horizontal travel. Stationary button taps and horizontal tool-strip scrolling remain available. The gesture is outside the document canvas. Both document types have active-typing dismissal/reopen/restart tests.

Geometry checks use the window containing the note or whiteboard canvas. Application bounds can include keyboard windows in a different orientation; those bounds are not the document viewport. Regression attachments capture the whole screen, and rotation audits compare a direct Simulator renderer capture when an app-only attachment is cropped.

Landscape typing checks read each native frame once and assert the canvas orientation, minimum visible height, actual text/paper intersections and hittable Done. They avoid a five-second polling predicate whose serial accessibility reads can outlast the deadline on the Gala Mac.

Drawing integrity checks run in the native iOS engine host. They preserve all five ink types, actual masked paths, transforms and stroke attributes through version2 saves, and accept genuine raw empty/nonempty drawings plus version1 monoline archives in document mode. Strict import mode rejects raw/version1 payloads, altered native bytes, changed metadata, bad checksums and missing checksums. `ClipboardValidationTests` pairs those failures with valid PNG bytes, requires no new media files and checks existing dependencies remain intact. A genuine empty version2 drawing with selected image content must still import successfully. These tests do not assume PencilKit throws for arbitrary garbage or that native serialization has canonical bytes. Focused native app and engine runs validate these archive boundaries; the complete shipping gate remains required.

Native test cases have a 600-second execution ceiling to accommodate complete mixed-selection, native input, history and process-restart flows. Individual control/content waits remain bounded, and geometry, exact content and saved-state assertions remain required. Xcode and Maestro still run sequentially.

Ordinary shared button actions require an enabled, hittable control and synthesize one 100 ms finger contact. Six legacy New Note, first Pen and history contacts use the same duration. Retained snapshots 26/27 show correctly centered 50 ms contacts giving press feedback without action delivery; snapshot 28 completes strict automatic conversion, original-ink preservation, history and restart on both devices after only this test-input change. No retry, alternate activation path or saved-content assertion is removed. This establishes duration sensitivity in the automation setup, not a physical-device defect or a proven UIKit cancellation cause. Coordinate taps, popup rows, text fields, writing paths, saved tiles and genuine long presses keep their existing gestures.

Title replacement opens the native edit menu, taps Select All and types the replacement, then asserts the field's exact value before confirming the rename. Select All uses one contact at its measured frame center after checking that the hittable control lies inside the real app window. The coordinate is anchored to the title field inside the expected alert: native39's activities and recording show XCTest automatically pressing Cancel when the popup was treated as an unrelated target. Deleting the prior character count from a tapped caret can leave a suffix: full gate 35's actual post-restart library capture shows `Whiteboard locked editing8`. Native Command-A passed the focused board case but left `Note Oct ` prefixes in three gate-37 note alerts. The replacement helper must verify the complete title rather than assume a caret position or keyboard shortcut selected it all. Existing note and whiteboard dismissal scenarios also check the exact renamed library tile and real saved text after restart.

`Scripts/test_editing.sh` defaults to both device families. Diagnostic runs may set `MBNOTES_EDITING_FAMILIES=phone` or `ipad` to investigate a failure sooner. These focused results do not replace the shipping gate, which always runs both sizes.

`-captureLibraryCreation` enables at most four fixed creation-marker groups per process, guarded by the automation build flag and `-uiTesting`. Legacy editor tests request these markers to distinguish button activation, completed save and requested presentation. The records contain no titles, paths or note content; normal app sessions emit none.
