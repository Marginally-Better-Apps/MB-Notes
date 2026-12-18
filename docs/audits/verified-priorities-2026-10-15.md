# Verified audit priorities, October 15, 2026

Three independent agents reviewed data integrity, security, and UX/test evidence. A fourth agent independently checked their combined findings against current source, including existing safeguards and reachable triggers. This report supersedes the priority ordering and broad failure descriptions in the October 13 audit.

The strongest priorities are same-note window ownership and provider credential isolation. Both problems are reachable through supported user actions without requiring damaged storage. Persistence recovery, safe imports and recording durability follow. Adding more drawing tools should wait until these paths have meaningful acceptance coverage.

## Scope and evidence

The reviews were read-only. No agent changed application code, ran Gala, modified simulators, sent provider credentials, or attempted an external exploit. The security reviewer ran a bounded local Swift XMLParser probe using the converter's actual HTMLBuilder source. It established script markup in generated HTML, not execution in WebKit.

A fresh `swift test --package-path Packages/NoteEngine --jobs 2` passed **121 tests in 27 suites**. Log: `/tmp/mbnotes-audit-20261015-engine.log`. This establishes portable engine checks, not native UI acceptance. No new complete iOS gate ran in this audit.

The 310 reviewed Swift, test, configuration and selected resource files had aggregate SHA-256 `b8635ca0fc335a4eee774f4ce72df7408c2f5edf7bee0787de155aba798af454`. Their contents did not change during review. The inventory is retained locally at `/tmp/mbnotes-audit-20261015-source.json`. This fingerprint is an audit scope marker, not a complete release-build fingerprint.

## Ranked findings and acceptance requirements

| Order | Finding | Independent verdict | Required proof before considering it resolved |
| --- | --- | --- | --- |
| 1 | Separate windows can overwrite the same note or board | Accepted, high priority, source-confirmed | Interleave two sessions against one package; edit text, ink and pages; close in both orders; reopen and verify content, history and referenced media. Also exercise actual iPad windows. |
| 2 | Changing provider or endpoint reuses the previous API key | Accepted, high priority, source-confirmed | Switch between two fixture origins using synthetic credentials; load models, test connection and send a request; assert the second origin receives none of the first origin's credentials. |
| 3 | Save failures still permit editor teardown | Accepted with qualifications, high priority | Obstruct real manifest/history writes, change metadata and content, press Back, retain the session, repair storage, retry, and verify reopened state and undo/redo on both sizes. |
| 4 | Imports allow unsafe active HTML conversion and unbounded extraction | Injection accepted; execution impact qualified. Extraction budgets accepted, medium priority | Reject/escape hostile ODF style values; prevent script/network activity in shared document rendering; test bounded extraction and cleanup, then verify useful imported content through the real UI. |
| 5 | Recording errors are suppressed; deletion removes files before save | Accepted, medium priority | Inject write/restart failures and verify an error plus a playable saved prefix. Fail metadata saving during deletion and preserve a consistent recoverable recording. Test actual capture/playback/restart and physical route changes. |
| 6 | Current editor interactions still lack complete acceptance | Qualified, symptom evidence exists | Diagnose caret reset, HEX Apply reachability, zoom auto-advance and slider endpoint behavior. Preserve strict saved-content checks; run affected scenarios on phone and iPad before a complete frozen-source gate. |

### 1. Same-note multiwindow overwrites

`MBNotes/Library/LibraryItemMenu.swift:28` offers another window for the same URL. `MBNotes/App/MBNotesApp.swift:105` and `MBNotes/Editor/EditorView.swift:35` construct independent editor models. `NotePersistenceService.swift:18` merges only tags before overwriting the complete manifest. `NoteHistoryStore.swift:73` writes each model's private history without checking whether another editor advanced the stored state.

Open A and B on the same note, save new content in A, then save or close stale B. B can overwrite the newer pages/elements/history. Pruning from B's private journal can also remove ink A still references. Main-actor serialization does not prevent sequential stale writes.

Whiteboard `storageRevision` does not reject stale callers. `Packages/NoteEngine/Sources/NoteEngine/Document/WhiteboardJournalStore.swift:27` calculates a newer revision and writes the caller's entire state. Prefer shared editing state or explicit single-writer ownership before introducing conflict merging. No two-window runtime reproduction was performed in this audit.

### 2. Provider credential isolation

`Packages/NoteIntelligence/Sources/NoteIntelligence/AI/AIService.swift:33` stores one key. `apply(_:)` at line 54 changes provider/URL/model without replacing it, and the settings screen also directly edits the base URL. Requests at `AIProviders.swift:90` send the retained key in Authorization and x-api-key headers. Loading models or testing the new endpoint is sufficient to disclose the old key to that endpoint's operator.

Scope credentials to the endpoint origin and select credentials explicitly when the origin changes. Device-only Keychain storage is already a useful protection at rest; it does not fix destination confusion. No real request or key disclosure occurred during review.

### 3. Failed-save closing, narrowed

`EditorModel.swift:675` catches save errors, while `close()` at line 690 marks the session closed and continues teardown. `EditorContent.swift:178` dismisses unconditionally. `WhiteboardModel.swift:402` and `WhiteboardEditorView.swift:89` have the equivalent failure boundary.

Previously committed pages/ink can recover from a successfully written journal. `MBNotesTests/WhiteboardTests.swift:210` already verifies pending ink survives failed writes and can be retried; whiteboards have a recovery slot. These safeguards make a blanket claim that save errors erase notes inaccurate.

Title and recordings are absent from `NoteUndoSnapshot` in `NoteUndoJournal.swift:5`, so those manifest changes lack the same recovery. Pending board input with both journal locations blocked also needs retention through attempted closing. Make successful persistence an explicit condition for teardown and preserve failed input. An ignored storage-failure candidate exists, but it is not integrated or accepted merely because its draft tests exist.

### 4. Import boundaries

`OpenDocumentConverter.swift:69` accepts arbitrary `fo:color`, then lines 76 and 104 insert it unescaped into an HTML attribute. The reviewer supplied valid XML with escaped quotes and script markup; generated HTML contained a literal script element. `DocumentImporter.swift:74` routes the result to a default WKWebView at line 180.

This is a confirmed markup-injection defect. Actual script execution, access to other notes, credential theft and native code execution were not demonstrated. Plain HTML imports already use the same active converter, so harden that shared rendering boundary as well as validating colors and escaping attributes.

`NotePackage.swift:141` and `OpenDocumentConverter.swift:27` extract archives without compressed-byte, expanded-byte or entry-count budgets. Note staging has cleanup and ZIP containment checks; the issue is peak resource exhaustion, not proven path traversal. ODF staging also needs cleanup. Pack ZIPs already enforce budgets and reject links at `PackInstaller.swift:77`; do not describe them as unbounded extraction.

Pack remote downloads still apply their size check after the entire response arrives at `PackInstaller.swift:143`. Folder staging copies before checking limits, and rejection paths can retain staging data. Bound those earlier and clean up failed attempts.

### 5. Recording durability

`LiveRecorder.swift:190` suppresses audio write errors and continues transcription. Lines 257 and 260 suppress input-tap and engine-restart errors. Surface these failures rather than leaving a recording that appears active.

`MBNotes/Recording/RecordingController.swift:273` deletes audio/transcript files before calling `editor.save()` at line 281. A failed history or manifest write can leave durable metadata pointing at media that has already been removed. Persist deletion successfully before removing files, or retain tombstoned media until the transaction commits. This is consistency after a user-requested deletion, not unauthorized deletion.

## UX findings that need diagnosis

The last retained complete expansion gate is full50 under `.gala/design/goodnotes-editing/full50-final/UIEvidence-20261009T023026Z-47038/`. It failed phone XCTest, phone Maestro and iPad XCTest. Phone had 414 passed, 7 failed and 1 skipped; iPad had 101 passed and 11 failed. Phone totals include model and engine checks, not 414 end-to-end journeys.

Later native52 checkpoint notes report focused phone passes for first-use, three typing/Done cycles, blocked-journal dismissal, circle-selection setup, diagram/page duplication, tape RGB and both ruler checks. These narrow earlier concerns but do not constitute a completed phone/iPad release gate. Do not present all full50 failures as current application defects.

The remaining useful focused targets are:

- Numbered lists: retained traces show the intended caret offset 7 changing to 16 about 16 ms later, before Return. Wrong insertion order is observed; the resetting caller remains unidentified. Diagnose selection ownership before altering list renumbering.
- Selection HEX: `CanvasSelectionMenu.swift:80` lacks an explicit submit/focus-dismissal path. The reviewed image shows valid input above the keyboard with Apply below it. `SavedElementFailureInteractionTests.swift:137` and line 143 swipe the whole app, with retained gesture starts inside the keyboard. Improve keyboard reachability and scope test scrolling to the form. The HEX parser is not established as defective.
- Zoom auto-advance: both focused cases pass initial magnification/pinch, then fail advancement. `ZoomWritingCoordinator.swift:62` uses a document-coordinate endpoint threshold, while the test targets a screen-derived rectangle. Tool-end timing also precedes delayed ink settling. Capture actual endpoints, thresholds and stable-commit timing before changing behavior.
- Stabilization: the retained endpoint result remains unresolved. A failed synthetic slider drag does not alone prove defective stabilization.

## Work to preserve and work still missing

Existing tests inspect real ink paths/colors, exact reopened text, transformed geometry, image pixels, tape cover order, keyboard removal and exported PDF text. Keep those assertions. Capture counts only establish that screenshots were uploaded; actual geometry/content review is still required.

Add complete Files import → annotation → archive share → reimport → saved-content verification, plus actual recording → playback → interruption/restart recovery. Current preseeded PDF fixtures and empty recording-inspector tests do not establish those journeys. Same-note multiwindow, split view, VoiceOver and large-document performance remain acceptance gaps.

The verifier explicitly rejected blanket claims of shipping Gala leakage, demonstrated archive path traversal, generic loss of all ink on save failure, and every old UI failure still being a current app bug. Reporter defaults are dormant without an endpoint. Model downloads already verify declared sizes/LFS hashes and use a completion marker. Those hardening topics rank below the confirmed defects above.

After fixing the ranked defects and passing affected scenarios on both sizes, freeze all tracked and untracked source, run the complete sequential optimized Gala gate, inspect PDFs and captures, and record the exact fingerprint. This audit changes the focus; it does not claim fixes have shipped or the expansion has passed.
