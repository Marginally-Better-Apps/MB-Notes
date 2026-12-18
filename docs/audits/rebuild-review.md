# Native UX rebuild review

The `ux-rebuild` branch starts from the existing dirty `ux-overhaul` tree. The whiteboard, history, pack, recording, import and test work remains part of the application. SwiftUI, UIKit and PencilKit were retained because they already support its document engine, native text editing and ink. Uncodixfy guided the hierarchy, restrained surfaces and spacing; the repository's brand palette and Liquid Glass requirements remain in effect.

## Findings and repairs

| Area | Observed problem | Resulting behavior |
| --- | --- | --- |
| Library creation | Crowded controls and unreliable small-phone placement | One primary compose action and a labeled Add menu; persistent search on compact screens |
| Background shortcuts | The horizontal edit menu hid creation commands behind Forward pagination | A native vertical creation dialog keeps the commands visible without lifting the library preview |
| Library gesture lifetime | A Boolean eligibility guard did not cancel window gestures already in progress | Opening the menu disables both recognizers immediately; modal eligibility changes cancel pending recognition |
| Collections | Nested notes were hard to find and location was unclear | All Notes includes descendants with folder locations; folder views retain direct contents |
| Selection and search | Short labels left untappable row whitespace; selection could obscure navigation intent | Full rectangular row targets, visible selection state/count, and folder-aware debounced search |
| Folder operations | Sidebar identifiers could select decorative images; mutations left stale paths | Combined accessible rows, repaired ancestor paths and mixed-parent operations |
| Editor hierarchy | Important modes and actions competed for space | Labeled View, Pen, Text and Select; Pages, Stickers and Insert; secondary actions in More |
| Editor navigation | Native toolbar promotion shrank More below 44 points | A shared measured SwiftUI header preserves Back, title, history and native menu actions with explicit targets on both note types |
| Largest text size | The title became an ellipsis beside an oversized chevron | The title uses the remaining header width, with a fixed-size chevron and its full name exposed to accessibility |
| Paper readability | Cornell's small section labels and date were too faint | Stronger text colors retain the template's pale guide lines and prominent note content |
| First use | iPad notes activated PencilKit's picker as soon as they opened | Notes and boards start in View on both sizes; Pen remains an explicit choice |
| Landscape typing | Keyboard and tool rows left too little visible paper | Short navigation header on compact landscape, hidden mode strip during typing, and measured caret visibility |
| Navigation after typing | The note's unstacked inset overlaid tools on its header | Explicit vertical layout keeps Back, history and More uncovered after Done |
| Text formatting | A color choice could shrink below a useful touch target | All ten color choices have 44-point targets; formatting and Done remain above the keyboard |
| Color affordance | Selecting black hid the palette symbol against the dark formatting bar | The symbol uses an adaptive foreground; the checked menu and accessibility value retain the selected color |
| Button activation | The extracted Done control changed the original primary-action API | Done again uses the button's primary action, consistent with the other native formatting buttons |
| Transcripts and AI | A hidden inspector added a nested adaptive split view around every note | The same recording and AI content opens through the editor's sheet coordinator, keeping the canvas free of that wrapper |
| Modal focus | PencilKit reclaimed the keyboard from Rename | Canvas focus is suspended during the alert and restored after dismissal; drawing resumes without another Pen tap |
| Share | Export could lag the active text/ink edit | Share prepares and saves the current document before rendering; the gate reads the actual resulting PDF |
| Redo after restart | Recovery compared an undone cursor with an older snapshot and manufactured an edit, clearing redo | Recovery uses the next redo entry's original baseline; disk-reopen regressions preserve valid redo and still recover interrupted edits |
| Dismissal | The editor could fail to reopen after an interactive close; iPad's native pan did not activate | Each presentation has its own session identity; editors accept downward drags on the tool strip on both device sizes; the standard full-screen transition keeps presentation gestures outside text input |
| Whiteboard reopen | Restoring a nonfocused text selection moved the viewport | Only the active text editor may reveal its caret; saved viewport and ink are checked after reopening |
| Whiteboard updates | Pen focus caused repeated observation updates | Deferred coalesced configuration and guarded responder changes stop the update loop |
| Whiteboard durability | Failed history writes could publish live state before durable storage | Writes precede publication; a versioned recovery journal preserves full history when the normal directory is obstructed |
| AI lifetime | Leaving the panel retained its request and model | Closing cancels unfinished work; Stop retains the partial answer; stale request completion cannot clear a newer request |

## Feature and ownership review

Notes, notebooks, infinite boards, typed text, PencilKit ink, undo/redo, paper and page management, stickers/emoji, object arrangement, imports, PDF sharing, folders, search, trash, themes, recording/transcripts and AI remain represented in the interface and source. Content stays in packs and the document engine rather than being replaced with fixed artwork.

Transcripts and AI now open in a modal sheet on iPad as well as iPhone. Full transcript viewing beside an editable note is no longer available. The active recording bar still shows the latest live line while the user writes, with pause, stop and transcript controls. This presentation change trades the previous simultaneous full-panel layout for a simpler editor hierarchy.

Canvas session commands, text controls, viewport geometry, page navigation, ink coordination, undo, history and persistence have distinct owners. Library collections, creation, operations and search are separate from presentation. Shared text/art editing serves both paged notes and whiteboards. Native UI tests complement engine and app model tests rather than substituting model checks for interaction evidence.

## Acceptance evidence

Diagnostic runs are retained under `.gala/design/`, including native screenshots, gesture recordings, result summaries and exported PDFs. They identified both product defects and invalid test assumptions, including iPad window movement from a title-bar drag and the compact header's overlap after typing. Failed runs are not release acceptance.

The complete Release gate runs native tests and Maestro sequentially on an iPhone SE and iPad mini with Gala capture enabled. It verifies rendered paper, actual ink, keyboard/menu dismissal, saved content after restart, and the current PDF text. Final gate and delivery results are recorded in `HANDOFF.md` after acceptance.

The final focused audits also separated invalid automation targets from product defects. Native creation dialogs expose nested button wrappers with the same identifier; explicit command queries avoid both that ambiguity and similarly named sidebar actions. Outside dismissal uses measured blank space rather than an obscured title. Maestro's default modal snapshot omitted the visible sticker picker; its documented workspace setting exposes that content. Picker identifiers then distinguish a Fire result from a search field whose value is Fire. The original saved-content and resulting-state assertions remain in the gate.

Simulator coverage does not establish Apple Pencil hardware feel, camera scanning, microphone quality, memory behavior on hardware, VoiceOver use or every iPad window size. Independent editing of the same note in multiple windows retains the existing behavior; no concurrent edit-merge policy was introduced.

The final text-routing revision leaves existing text/object hits intact and routes blank Text-mode touches beneath the ink canvas, so PencilKit tiled recognizers do not own document text placement. First-use and rotation tests still require the original single tap and actual saved text.


## Library toolbar review

Selection status has its own bottom toolbar item with a complete, single-line label and no shared glass background. Move and Delete retain separate 44-point controls. The native selection regression checks the full count, natural text width, one-line height, action bounds and nonoverlap, then clears all selected items and verifies the disabled actions before reopening the saved notes.

Folder Actions uses a UIKit button with a declared 44-point height and a middle-truncated title capped at 120 points on compact layouts and 200 points on regular layouts. Its accessibility value retains the complete folder name. Rename, customization, move and deletion keep their existing owners, and the native back button stays in place. The regression requires a single bottom-edge tap to open Move, checks separation from the other navigation controls, and verifies the moved notebook after restart.

The compact folder title scales its headline through UIFontMetrics up to 22 points, preventing vertical clipping inside the 44-point native control. Trait-category changes refresh that font; the complete name remains accessible. The existing largest-text native flow opens School, uses one bottom-edge tap to rename, cancels the actual alert and returns through native Back before its original saved-note checks. This expanded acceptance passed the final full gate on both sizes.

Focused Gala job `20261007T172404Z-21dde8` passed all six native cases across iPhone SE and iPad mini. Actual captures in `.gala/design/focused-library-title-accessibility-native-audit/` show complete single-line `3 Selected` and `Select Items` labels, separated selection actions, renamed folder titles clear of Back and trailing controls, and unclipped School titles at the largest tested text size. The single bottom-edge menu interactions, cancellation and saved-content checks passed.

## Final acceptance and delivery

Complete Release gate `20261007T174333Z-df8338` passed 188 Xcode cases with one expected phone-only skip and zero failures, plus 60 macOS engine tests, all six Maestro flows and both actual PDF checks. Capture validation recorded 119 screenshots, 5712 log uploads and zero crashes. Complete bundles, diagnostics, 157 native PNGs and artifact sets are preserved in `.gala/design/release-final-native-audit/`. Independent final reviews inspected 24 library/settings and 20 editor screenshots across both sizes with no material visual issue. Largest-text phone editor rows retain horizontal scrolling.

Gala delivered build 7 from that unchanged source in job `20261007T192331Z-9b0b45`. The signed package, profile, production settings and private HTTPS installation page were verified. `HANDOFF.md` records the install link, exact case breakdown, presentation tradeoff and physical-device limits.
