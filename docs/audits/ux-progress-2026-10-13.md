# UX progress and code audit, October 13, 2026

Follow-up: the [October 15 independently verified audit](verified-priorities-2026-10-15.md) supersedes this report's priority ordering and qualifies its broad save-failure and historical UI-failure descriptions.

The `ux-rebuild` branch has substantial editor and library functionality plus meaningful interaction tests. The Goodnotes expansion does not have a verified full release pass. Stabilizing input, persistence and the test gate should take priority over adding more tools.

This audit reviewed the current working tree, native UI tests, Maestro flows, gate scripts, retained test summaries, selected captured images, import/export, AI credentials, downloads and recording writes. It ran the current portable NoteEngine suite successfully: **121 tests in 27 suites**. It did not rerun the multi-hour iOS gate, verify physical hardware, scan dependency advisories, or demonstrate an exploit. Existing uncommitted app changes were preserved; this report is the only intentional source-tree addition.

## Evidence and confidence

| Evidence | Result | What it establishes |
| --- | --- | --- |
| Current `swift test --package-path Packages/NoteEngine --jobs 2` | 121 passed | Portable format, geometry, history, editing and pack behavior |
| October 7 complete UX gate | Phone 158 passed / 1 skipped; iPad 30 passed | Earlier UX overhaul passed its then-current gate |
| October 9 full expansion gate, full50 | Phone 414 passed / 7 failed / 1 skipped; iPad 101 passed / 11 failed | Broad functionality works, expansion still fails acceptance |
| Later native49 focused evidence | Two tests passed on each size | Those selected scenarios passed, not the complete expansion |
| Native51 | Zero completed tests, build failed | No runtime confidence |
| Native52 | Empty command-result JSON; continuation notes describe partial results | No completed full-pass claim is justified |

The full50 authoritative retained evidence is `.gala/design/goodnotes-editing/full50-final/UIEvidence-20261009T023026Z-47038/`. Its `gate-summary.json` fails phone XCTest, phone Maestro and iPad XCTest. The client result also records artifact-fetch trouble; use the preserved worker summaries for actual test outcomes. Its eight-hour test duration illustrates the cost of repeatedly running the broad suite.

Tests are substantive. `MBNotesUITests` currently has 126 test methods, and `.maestro` has five scenario files plus configuration. Parameterized and device-specific execution counts differ from method counts. Native tests draw actual ink, inspect stroke state and object geometry, exercise undo/redo, verify keyboard dismissal, and reopen saved notes after process restart. `CanvasFirstUseTests` checks the first single paper tap and three separate typing/Done cycles. The gate inspects actual exported PDF text and requires optimized-app logs and screenshots. Phone XCTest includes app and native engine tests; the iPad gate selects interaction suites rather than repeating every model suite.

Selected full50 images reviewed here include the iPad saved first-use note thumbnail, note zoom-writing viewport and phone Done contact diagnostic. The iPad first-use capture visibly contains the expected saved text even though reopening failed. That failure does not establish lost content. The zoom capture shows real rendered ink and paper, but a screenshot alone cannot establish correct automatic advancement.

## Goodnotes progress

Implemented code and interaction coverage now include notebooks and whiteboards; several pen styles, pencil and highlighter; eraser modes; ruler and stabilization; mixed ink/object lasso selection; transforms and clipboard; shapes with diagram attachments and locks; study tape; image cropping; reusable elements; eyedropper; selected-character rich text and lists; document search; bookmarks, outlines and page rotation; durable history; PDF sharing; and configurable AI.

Implementation is ahead of release verification. The dated behavior inventory in `docs/GOODNOTES-EDITING.md` explicitly leaves many native gates pending. It is an October 7 comparison, not a newly checked statement about today's Goodnotes product.

Major remaining gaps include full-page typed text, sticky notes, internal/external document links, toolbar customization, handwriting reflow/spellcheck/math, advanced layers, sync and collaboration. Audio replay and Pencil hardware behavior still need dedicated acceptance. Smaller gaps include mixed-selection arrangement/alignment guides, drawn tape patterns, numeric ruler controls and complete per-tool palettes. Existing recording/transcript support does not prove Goodnotes-style synchronized replay parity.

## Findings to fix

1. **High, data integrity: failed persistence does not prevent closing.** `EditorModel.swift:675` catches save failures and only sets an error; `close()` shuts down the canvas and marks the model closed before calling save. `EditorContent.swift:174` then unconditionally invokes `onClose()`. `WhiteboardModel.swift:402` and `WhiteboardEditorView.swift:89` have the same save-error/dismissal gap. `EditorModel.swift:305` restores previous ink when history recording fails, so newly drawn user input is discarded. Make save/close success explicit, retain failed input, and provide Retry/Keep Editing before teardown. Verify real journal/manifest failures, additional input during the outage, repair, retry, meaningful undo/redo, and restart on both device sizes. An ignored storage candidate exists under `.gala/design/goodnotes-editing/next-storage-integration-draft/`; it is neither integrated nor runtime-accepted.

2. **High, credential privacy: provider changes reuse the previous provider's API key.** `AIService.swift:33` stores one global `apiKey`; `apply(_:)` at line 54 changes provider/URL/model without replacing it. `AIProviders.swift:90` sends that key in both Authorization and x-api-key headers to the configured endpoint. Changing from one service to another and loading models or testing the connection sends the old credential to the new service. Scope credentials to provider/origin and make custom endpoint changes explicit. Add a UI test switching between two local fixture endpoints and assert the second receives none of the first endpoint's credentials. Keychain storage itself uses a device-only accessibility class, which is a useful existing protection.

3. **Medium, hostile-file resource exhaustion: note ZIP imports have no extraction budget.** `NotePackage.swift:138` directly extracts `.mbnotes` without compressed-size, expanded-size or file-count limits. A crafted file can consume storage and extraction time before its manifest is checked. ZIPFoundation performs containment and CRC checks, so this is not a claim of generic ZIP path traversal. Adopt bounded extraction, staging cleanup and explicit link rejection, then test oversized, high-entry-count and malformed archives plus UI error recovery without changing the existing library. Pack ZIP staging already has budgets and rejects links.

4. **Medium, recording integrity: write/restart errors are suppressed.** `LiveRecorder.swift:190` ignores audio-file write failure and still feeds transcription; lines 257–260 ignore input-tap and engine restart failure after a configuration change. The recorder can appear active while saved audio is incomplete or capture has stopped. Surface a recording error and retain recoverable audio. Test failing storage and route changes, then verify saved playback/transcript behavior on hardware. Existing UI checks for the empty recordings inspector do not cover this.

5. **Medium, download/storage limits: pack limits are checked too late on some paths.** `PackInstaller.swift:143` downloads the entire response before applying the 50 MiB limit. Folder staging copies the full tree before checking the 200 MiB/file-count limits. Failed `stageSync` paths also lack staging-directory cleanup. Bound transfers while receiving, validate folders before copying, and remove failed staging trees. Verify cancellation, oversize responses, repeated failures and retained disk usage.

6. **Privacy boundary requiring release checks: Gala reporting captures real screen and console content.** `MBNotesApp.swift:14` starts reporting; `GalaReporter.swift:12` enables it whenever a report URL is present, including optimized builds. Default project settings leave the URL empty. This audit found no evidence of unintended public-build uploads. Still, a report-enabled delivered build can upload visible notes after three seconds and forward console output. Validate the final signed app's reporting settings and make diagnostic capture an explicit build choice. Keep required gate capture enabled.

Additional hardening: `HuggingFaceDownloader.swift:110` uses server-provided paths without a local containment check. Checksums protect LFS file contents but do not validate destinations. `NotePackage.fileURL` rejects lexical traversal but does not resolve symlinks. These deserve boundary tests; this audit did not establish a reachable archive escape or arbitrary code execution.

## Interaction failures and verification gaps

Full50 failed first-use Done/reopening, selection HEX controls, note/board zoom writing, native ruler checks, numbered-list insertion, tape thumbnails, iPad blocked-journal dismissal, circle-selection setup, diagram movement and stabilization-slider endpoint checks. Some fail during setup or screenshot measurement before the intended feature is exercised. Later helper changes and partial focused results exist. Treat them as unresolved verification until the exact current source passes both sizes, rather than labeling every failure a proven app defect.

The numbered-list assertion expected `Milk / Eggs / Bread` and got `Milk / Bread / Eggs` on both sizes. Zoom advancement remained under investigation in the latest retained continuation. Those are useful focused debugging targets. Do not weaken resulting-state assertions to obtain a green gate.

Missing confidence includes real microphone/audio interruption and recovery, Pencil and hover/squeeze, camera scanning, split view/multiwindow conflicts, VoiceOver, large-document memory/performance, and security regression fixtures. NoteIntelligence has no dedicated package test target. Deterministic remote AI lifecycle tests already provide useful cancellation coverage.

Large uncommitted and untracked changes make reproducibility harder. Freeze a source fingerprint with every acceptance result and include the untracked Swift/test files in any eventual commit. `HANDOFF.md` still describes per-word styling as absent even though current rich-text code and tests implement it. Reconcile progress documentation against accepted evidence.

The next acceptance sequence should address data-loss and credential handling, resolve the current focused interaction failures, then run one frozen complete Gala gate sequentially with actual PDF/capture review. Physical-device checks and the missing major capabilities remain separate work. A clean test percentage alone is not release acceptance.
