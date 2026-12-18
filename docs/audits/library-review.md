# Library follow-up review

The first optimized Gala build provides a real screenshot for this review. Evidence is `/Volumes/BlenderBuild/gala-engine/projects/mb-notes-4b5c2b5b/runs/20261007T041358Z-0507f5/UIEvidence-20261007T041358Z-95626/Reports/20261007T041811.929434Z-screenshot-0b83617d.png`. This is the initial implementation build, before the changes described below. A fresh capture of the revised screen is still required.

## What the capture proves

- The previously hidden creation menu now has a visible plus action beside More. One-tap compose remains at the lower right. The system navigation and search bars retain Liquid Glass.
- All Notes now includes the Welcome notebook from School. The visible School location under its title explains why the same notebook also appears inside that folder.
- The compact grid has two readable columns. The notebook title is legible at the shown device size, and its cover is recognizable.
- The main content remains a plain library with native headings and previews. There are no decorative panels, metrics, gradients, or promotional blocks.

The remaining composition problem is clear. One large School glyph consumes about 180 logical points between the Folders heading and the Notes section. The first useful note appears far down the screen despite the library having only one folder and one note. A gallery-sized folder shape carries less useful information than the note preview beneath it.

## Changes after that review

Compact gallery folders now use full-width 52-point rows with the customized symbol, folder name, and item count. Notes and pinned notes retain their two-column previews. Pinned notes stay first. The rows preserve `folder-tile-*` accessibility IDs, context actions, drag/drop, selection, and item-frame exclusion for blank-space shortcuts. iPad keeps folder thumbnails where wider grids make them useful. Folder row labels include the folder type and item count for VoiceOver.

The first source review also found behavior that deserved another pass. Multi-selection now permits moving items from several parent folders into an existing parent. Items already there remain untouched. Selecting a folder and one of its descendants does not try to move or delete the descendant a second time. Navigation path resets now belong only to the sidebar selection binding, so restoration and rename/move updates retain valid nested paths.

Search now has an explicit pending state and cancels the underlying scan when the query changes. It finds folder names and saved whiteboard typed elements, shows folder locations, and keeps no-results distinct from pending work. The shared `LibrarySearchModel` owns that lifecycle. `LibraryCollection` owns root aggregation, sorting, groups, and location labels. Creation and view menus have their own small views, and `LibraryOperations` owns file mutations and navigation announcements.

Settings keeps native forms. AI connection testing and model discovery disable the running action to avoid duplicate requests; missing provider setup produces a visible result. Pack links use a native form that validates HTTPS before closing and keeps invalid input available for correction. App icon failures return to an alert on Settings. File picker errors are reported, with user cancellation ignored. Scanner delegate failures can report through the library's existing error presentation. Theme, AI settings, About, and pack link entry now have separate files.

## Evidence still required before delivery

The updated compact folder layout needs a fresh capture. Review a populated library, long names, selection markers, search results, and the Add menu on iPhone. Review an open iPad sidebar and a narrow multitasking window. Confirm that keyboard and menus dismiss without moving underlying content.

The test agent has added E2E checks for visible creation, All Notes descendants, list/gallery selection, Recents rename, repaired folder navigation, search, invalid pack links, real fixture-backed model discovery and connection testing, and an iPad sidebar drag with saved-state verification. Those are source additions until the Gala gate executes them. Parsing and whitespace checks passed locally, but they do not prove UI behavior.

Camera scanning and alternate-icon failure require device checks or a controlled failure path in addition to the simulator gate. No claim of hardware validation is made here. The final release report should identify the actual tests and captures that passed.

## Integration touch and accessibility review

An initial quick-note tap in the first gate did not reach its action, while subsequent attempts did. That build still used the earlier background gesture configuration. The integrated code rejects navigation bars, toolbars, controls, text inputs, and item frames before accepting a background gesture. It also sets `delaysTouchesEnded` to false on the optional double-tap shortcut. This source review found no reason to replace native toolbar Buttons.

The background recognizers now also leave accepted touches uncancelled. They are disabled while search is presented or a creation/editor presentation is active. Empty-state action Buttons contribute their frames to the same exclusion list as notes and folders. The existing repeated-launch quick-note test and blank-space gesture test cover this interaction boundary in the next gate.

Long note, folder, and search-result names now get two lines in rows. Location labels keep both the beginning and end of a long path, and VoiceOver note descriptions include the full location so duplicate titles can be distinguished. Opening a search result explicitly dismisses search before navigating or presenting its note. The existing saved-content search test should also assert that the keyboard disappears. These are focused corrections after source inspection, pending runtime evidence.

## Third review on iPhone SE

The new evidence is `/tmp/mbnotes-second-startup.png`, a 375 by 667-point iPhone SE capture from the second optimized gate. It shows the revised compact folder row and exact brand ink palette. This review does not use the earlier larger-iPhone screenshot.

School now occupies one 52-point row, including its customized symbol and count. The Welcome notebook is visible in All Notes, and its School location explains the grouping. The two-column preview is large enough to recognize the cover and read its title. More, Add, search, and one-tap compose all fit on screen. The layout has a clear collection heading and ordinary content sections.

The SE exposes a small spacing problem. Section spacing plus header top padding leaves the date at the edge of the bottom toolbar's shadow. Compact sections now use 16-point spacing and omit the extra 8-point header top padding. That saves 20 points above the note metadata without reducing previews or removing the reserved second title line that aligns items in a gallery row.

The second gate also supplied stronger evidence for the intermittent compose failure. App PID 16468 remained in the library after a single compose tap in `testEndPull`. Its captured logs contain no Quick note tap received, saved, or editor requested events. The final accessibility snapshot has a placeholder Search field and no Keyboard element. This was a missed action, not an editor load failure or a typed search. The same process logged UIKit assertions that the bottom search item was being supplied by a navigation item that did not match the hosting view controller's navigation item.

One-tap compose therefore now shares the native trailing action group with More and Add on both iPhone and iPad. The compact bottom bar contains only native search, with no spacer or adjacent compose hit region. The compose ID and saved-note action are unchanged, and its label has a 44-point target. Folder title menus stay on one line so long names do not crowd those actions on SE. The assertions support changing this arrangement, but the next gate must still prove the repair through repeated single-tap launches and real saved-note verification. A fresh capture is also needed to review the new trailing group on SE and iPad.

## Second gate failure diagnosis

The folder rename test reached the intended alert. App PID 20620 shows an Alert titled Rename, a focused TextField with placeholder Name and value School, and Cancel and Rename buttons in `Reports/20261007T045940.586107Z-log-f984b967.log` from the second run. The native alert does not preserve the SwiftUI text field's `rename-name-field` identifier in its accessibility tree. The failed query was therefore narrower than the actual interface. The test should select the sole text field within the Rename alert and continue through saved navigation verification. Destination folder creation completed before this failure. These logs do not justify changing the product's rename presentation.

The pack-link test opened Settings, then queried Packs without scrolling. On iPhone SE that row sits below the visible portion of the native form. Root added bounded scrolling for Settings navigation rows. The failure happened before the pack-link form opened, so it provides no evidence against the link validation behavior. Both tests need another gate run to verify their complete actions.

The saved-text search result opened its note and dismissed the keyboard. The short School folder result failed to open after a single tap at the row center, x187.5 and y133. App PID 23650's final tree still showed All Notes, School search results, and the focused search keyboard. This evidence is in the app's `StandardOutputAndStandardError-com.marginallybetter.notes.txt` under the second run's XCTest Staging directory. The plain search Button had a content-sized label without an explicit rectangular touch area. Its label now fills the available width with a minimum 44-point height and a rectangular content shape. A result-action log will distinguish another missed tap from a dismissal or navigation failure. The existing E2E test still uses one result tap and must verify the folder and dismissed keyboard in the next gate.

The sidebar test reached Folders successfully. PID 24442's accessibility query selected the decorative School image because SwiftUI propagated the row's identifier to both the image and text. The image reported no visible hit point. Sidebar collection labels now combine their children into one accessibility element. Folder rows hide the decorative icon from accessibility, identify the folder by name, and expose the note count as a value. The existing sidebar deletion and iPad drag tests must exercise this changed accessibility structure in the next gate.

The Recents test's relaunch did not open Recents. PID 27996's final tree contained All Notes note tiles and the School folder, with no `recent-note-*` rows. The test had assumed a launch argument would replace the scene's restored selection. It now opens the native sidebar and taps Recents, then uses the same visible navigation to select All Notes for the final saved-rename check. App restoration behavior is unchanged.

Final source review found that short empty note rows could have the same content-sized touch area as the short folder search result. `NoteRow` and the selection row label now fill the available width and define a rectangular touch area. The existing list selection test now creates an empty note named A, taps trailing row whitespace to select it, verifies the count and folder selection, opens its empty page from the row center, and opens the original typed note from trailing whitespace to check its saved text. The shared row also supplies the Recents touch area. These additions are pending the next gate snapshot.

## Third gate legacy gesture diagnosis

The small-phone blank-space menu is a native paginated edit menu. PID 37922's captured tree exposes MenuItem elements for New Note and New Notebook, followed by Back and Forward buttons. New Folder appears on a later page. The test queried Buttons directly and never advanced the menu. It now waits for the real menu item and uses bounded native Forward taps to find New Folder, then verifies the folder form opens.

PID 37904 proves that the double-tap test's dismissal coordinate landed on the Welcome notebook. Its editor navigation title was Welcome to MB Notes, and no quick-note creation event occurred. The menu's New Note Button check had also matched the compose toolbar instead of the MenuItem. The test now checks the actual MenuItem, dismisses through the inert All Notes title, verifies the library is still open, recomputes real blank space, and double-taps there. It verifies the newly created note title, writes text, checks exactly one created note, and reopens its saved text after restart. No product gesture behavior changed for these test corrections.

Fresh third-gate captures `20261007T053807.730728Z-screenshot-11525b1e.png` and `20261007T053823.716773Z-screenshot-89c847ba.png` show the SE library with More, Add, and compose together in the trailing native toolbar. All three fit visibly, and the School folder row, Welcome preview, title, location, date, and bottom search are visible in light appearance. The final iPad capture review is still outstanding.

The third-gate AI test reached its provider. The fixture log records model discovery and a chat completion with HTTP 200 at 00:49:25 and 00:49:28. PID 41984's Test Connection button occupied y647 through y699 on the 667-point SE screen; the native hit point was in its narrow visible portion. The response row beneath it was outside the viewport and absent from the lazy form's accessibility tree. The test now scrolls each control fully into the visible viewport and scrolls the result row into view before checking the same exact fixture response. No AI provider or result behavior changed for this correction.

The sidebar confirmation correctly asked before deleting School. PID 43386's native Popover contained a Sheet titled `Delete "School" and its contents?`, explanatory text, and Delete Folder. It did not include a Cancel button. The test now uses Cancel where the system presents it, or taps the inert Folders title outside the native popover. It verifies the destructive action disappears, opens the preserved Welcome notebook's actual page, and repeats that saved-folder and notebook check after restart. Product deletion and confirmation behavior is unchanged.

## Third gate Maestro and iPad evidence

Three phone Maestro flows passed: visible creation with persistent editor tools, text and durable history, and whiteboard ink and reopening. The folder flow created New Folder because its ambiguous `tapOn: Name` selected the new persistent label rather than the field. The failure screenshot and hierarchy show `folder-tile-New Folder`. The flow now uses the name-field and create-button identifiers and still requires the actual E2E folder before opening it. YAML parsing passed; this update has not run yet.

The sticker Maestro failure screenshot shows Search Stickers in the medium sheet, but the captured hierarchy omits the entire sheet and exposes the dimmed editor. Root owns the sticker search and sheet corrections. This evidence does not justify weakening the sticker search or saved-content assertions.

The third iPad run has passed current-folder rename/move, invalid pack links, internal sidebar dragging with restart verification, and page reordering. Its early failures include a text entry coordinate outside the paper, a sticker search field without keyboard focus, and a rename field without keyboard focus. Root owns those editor and shared-helper corrections. The iPad AI provider test also reached the fixture successfully, with model and chat requests returning HTTP 200, while the old query did not find the result row. The pending result-scroll correction covers the lazy-form query boundary.

Portrait iPad capture `20261007T061206.435516Z-screenshot-4ca1692d.png` shows a readable sidebar, grouped native actions, the Welcome notebook, and its repaired `Destination/Renamed School` location. It preserves room for more columns without enlarging a folder to the full content width. The landscape capture at 061330 shows clipped toolbar glyphs and a partially rendered thumbnail during or near the orientation change. Treat it as transition evidence, and review a stable landscape attachment before making a final usability claim.

## Icon matching error follow-up

Enabling Match App Icon to Theme now handles the alternate-icon completion and routes an error to the same visible Settings alert used by theme selection. The light Settings flow clicks the real switch off and on and verifies its resulting state. This addition awaits the next gate; it does not simulate an operating-system icon error or establish physical-device icon behavior.
