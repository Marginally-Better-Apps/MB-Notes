import XCTest
import UIKit

/// Secondary actions exposed by the redesigned library and editor.
final class UXFeatureInteractionTests: UIInteractionTestCase {
    func testPDFShareExportsCurrentEditAndDismissesToSavedContent() {
        let app = launch()
        createQuickNote(in: app)
        tap("editor-mode-pen", in: app)
        tap("editor-more", in: app)
        tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: "Share verification note")
        app.alerts.buttons["Rename"].tap()
        checkControls(["editor-back", "editor-undo", "editor-redo", "editor-more"], in: app)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["editor-mode-pen"].isSelected)
        // Renaming must return focus to drawing without an extra Pen tap.
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.2))
            .press(forDuration: 0.05,
                   thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.25)),
                   withVelocity: 150, thenHoldForDuration: 0.1)
        let ink = app.images["note-ink"].firstMatch
        expectInkCount(1, element: ink)
        tap("editor-undo", in: app)
        expectInkCount(0, element: ink)
        enterText("Unsaved share fixture", in: app, closeKeyboard: false)
        tap("editor-more", in: app)
        tap("editor-share", in: app)
        tap("PDF", in: app)
        // iOS 26 exposes sharing actions as cells, with remote service children.
        let copy = app.descendants(matching: .any).matching(identifier: "Copy").firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 15), "The actual PDF activity sheet must open")
        XCTAssertTrue(copy.isHittable)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "System PDF share sheet for the current text edit"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let close = app.descendants(matching: .any).matching(identifier: "Close").firstMatch
        if close.exists && close.isHittable {
            close.tap()
        } else {
            let popover = app.popovers.firstMatch
            XCTAssertTrue(popover.exists, "A Share popover without Close must dismiss through its outside area")
            let offsets = [CGVector(dx: 0.05, dy: 0.25), CGVector(dx: 0.95, dy: 0.25),
                           CGVector(dx: 0.05, dy: 0.5), CGVector(dx: 0.95, dy: 0.5),
                           CGVector(dx: 0.1, dy: 0.9), CGVector(dx: 0.9, dy: 0.9)]
            let outside = offsets.first { offset in
                let point = CGPoint(x: interactionWindow(in: app).frame.minX + interactionWindow(in: app).frame.width * offset.dx,
                                    y: interactionWindow(in: app).frame.minY + interactionWindow(in: app).frame.height * offset.dy)
                let keyboard = app.keyboards.firstMatch
                return !popover.frame.contains(point) && (!keyboard.exists || !keyboard.frame.contains(point))
            }
            guard let outside else { XCTFail("The Share popover needs an outside dismissal area"); return }
            let region = app.otherElements["PopoverDismissRegion"].firstMatch
            XCTAssertTrue(region.waitForExistence(timeout: 5))
            let point = CGPoint(x: interactionWindow(in: app).frame.minX + interactionWindow(in: app).frame.width * outside.dx,
                                y: interactionWindow(in: app).frame.minY + interactionWindow(in: app).frame.height * outside.dy)
            XCTAssertTrue(region.frame.contains(point))
            region.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: point.x - region.frame.minX, dy: point.y - region.frame.minY)).tap()
        }
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["text-format-done"].exists)
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Unsaved share fixture")
        tap("editor-back", in: app)
        tap("note-tile-Share verification note", in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Unsaved share fixture")
        capture("PDF sharing returns to content that survives reopening", in: app)
    }

    func testInvalidPackLinkStaysOpenWithClearError() {
        let app = launch()
        openSettings(in: app)
        scrollToAndTap("settings-packs", in: app)
        tap("pack-add-button", in: app)
        tap("pack-add-link", in: app)
        let field = app.textFields["pack-link-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("http://invalid.example/pack.mbpack")
        tap("pack-link-add", in: app)
        XCTAssertTrue(app.staticTexts["pack-link-error"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["pack-link-error"].label, "Enter a valid HTTPS link to a pack.")
        XCTAssertEqual(field.value as? String, "http://invalid.example/pack.mbpack")
        capture("Invalid pack link remains editable with its error", in: app)
        tap("Cancel", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Packs"].exists)
    }

    func testRemoteAIConnectionAndModelsUseActualProvider() {
        let app = launch(extraArguments: ["-ai.backend", "remote", "-ai.baseURL", "http://127.0.0.1:18766/v1", "-ai.model", "fixture"])
        openSettings(in: app)
        scrollToAndTap("settings-ai", in: app)

        let form = app.descendants(matching: .any)["ai-settings-form"].firstMatch
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        func bringIntoView(_ element: XCUIElement) {
            for _ in 0..<8 {
                let viewport = form.frame.intersection(interactionWindow(in: app).frame)
                if element.exists {
                    let frame = element.frame
                    if element.isHittable && viewport.contains(frame) { break }
                    if !frame.isEmpty && frame.minY < viewport.minY {
                        form.swipeDown()
                        continue
                    }
                }
                form.swipeUp()
            }
            XCTAssertTrue(element.waitForExistence(timeout: 5))
            XCTAssertTrue(element.isHittable)
            let viewport = form.frame.intersection(interactionWindow(in: app).frame)
            XCTAssertTrue(viewport.contains(element.frame), "The complete control or result must be visible on the small phone")
        }

        let load = app.buttons["ai-load-models"]
        bringIntoView(load)
        tap("ai-load-models", in: app)
        XCTAssertTrue(app.buttons["Available Models"].waitForExistence(timeout: 10))
        let test = app.buttons["ai-test"]
        bringIntoView(test)
        tap("ai-test", in: app)
        let result = app.staticTexts["ai-connection-result"]
        // A form exposes its lazy result row only after scrolling below the action.
        // isHittable alone also accepts controls with just a few visible pixels.
        bringIntoView(result)
        let reply = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Fixture overview: Notes explain how plants convert sunlight into energy."), object: result)
        XCTAssertEqual(XCTWaiter.wait(for: [reply], timeout: 10), .completed)
        XCTAssertTrue(test.isEnabled)
        capture("Remote AI connection test completed through its real provider", in: app)
    }

    func testSidebarFolderDeletionConfirmsAndCancelPreservesNotes() {
        let app = launch()
        let school = showSidebarFolder("School", in: app)
        school.press(forDuration: 0.7)
        tap("Delete", in: app)
        XCTAssertTrue(app.buttons["Delete Folder"].waitForExistence(timeout: 5))
        capture("Populated sidebar folder asks before deletion", in: app)
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            // Native popover confirmations cancel by tapping outside their sheet.
            XCTAssertTrue(app.popovers.firstMatch.waitForExistence(timeout: 5))
            let title = app.navigationBars["Folders"].staticTexts["Folders"].firstMatch
            XCTAssertTrue(title.exists)
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.buttons["Delete Folder"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(school.exists)
        XCTAssertTrue(school.isHittable)
        school.tap()
        tap("note-tile-Welcome to MB Notes", in: app)
        XCTAssertTrue(app.images["page-surface-1"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons["editor-title-menu"].label, "Welcome to MB Notes")
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        showSidebarFolder("School", in: reopened).tap()
        tap("note-tile-Welcome to MB Notes", in: reopened)
        XCTAssertTrue(reopened.images["page-surface-1"].waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.buttons["editor-title-menu"].label, "Welcome to MB Notes")
        capture("Cancelled folder deletion preserves the notebook after restart", in: reopened)
    }

    func testIPadSidebarDropMovesSavedNoteIntoFolder() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            throw XCTSkip("Sidebar drag destination is covered by the iPad gate")
        }
        let app = launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        createQuickNote(in: app)
        enterText("Dragged into the sidebar folder", in: app)
        tap("editor-back", in: app)
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        let school = showSidebarFolder("School", in: app)
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: school.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: 150, thenHoldForDuration: 0.5)
        school.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        capture("iPad note moved by dropping on sidebar folder", in: app)
        note.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Dragged into the sidebar folder")
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("folder-tile-School", in: reopened)
        let moved = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(moved.waitForExistence(timeout: 10))
    }

    func testSearchOpensFolderAndSavedTextResult() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Botany search fixture", in: app)
        tap("editor-back", in: app)
        let search = openSearch(in: app)
        search.typeText("Botany search fixture")
        let result = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "search-result-Note ")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        result.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Botany search fixture")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        capture("Search opens actual saved note content", in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = launch(keepLibrary: true)
        openSearch(in: reopened).typeText("School")
        tap("search-result-School", in: reopened)
        XCTAssertTrue(reopened.buttons["Folder Actions"].waitForExistence(timeout: 10))
        XCTAssertTrue(reopened.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Opening a folder search result must dismiss the search keyboard")
        XCTAssertTrue(reopened.buttons["note-tile-Welcome to MB Notes"].exists)
    }

    func testCurrentFolderRenameAndMoveKeepItsContentsReachable() {
        let app = launch()
        func checkFolderTitle() {
            let actions = app.buttons["library-folder-actions"].firstMatch
            XCTAssertTrue(actions.waitForExistence(timeout: 5))
            XCTAssertTrue(actions.isHittable)
            XCTAssertEqual(actions.label, "Folder Actions")
            XCTAssertEqual(actions.value as? String, "Renamed School",
                           "The complete folder title must remain accessible when visually shortened")
            // Allow floating-point CGRect precision while rejecting smaller targets.
            XCTAssertGreaterThanOrEqual(actions.frame.height, 44 - 0.01)
            let bar = app.navigationBars["Renamed School"]
            XCTAssertTrue(bar.frame.contains(actions.frame))
            for button in bar.buttons.allElementsBoundByIndex where button.isHittable {
                guard button.identifier != "library-folder-actions", button.label != "Folder Actions" else { continue }
                XCTAssertFalse(actions.frame.intersects(button.frame),
                               "Folder title overlaps native navigation action \(button.label)")
            }
        }
        createFolder("Destination", in: app)
        tap("folder-tile-School", in: app)
        tap("Folder Actions", in: app)
        tap("Rename", in: app)
        replaceText(in: app.alerts["Rename"].textFields.firstMatch, with: "Renamed School")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.buttons["note-tile-Welcome to MB Notes"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Renamed School"].exists)
        checkFolderTitle()
        capture("Renamed folder title fits between native navigation controls", in: app)
        app.buttons["library-folder-actions"].firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)).tap()
        tap("Move…", in: app)
        tap("move-destination-Destination", in: app)
        XCTAssertTrue(app.buttons["note-tile-Welcome to MB Notes"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["Renamed School"].exists)
        checkFolderTitle()
        capture("Renamed and moved current folder remains open", in: app)
        app.terminate()

        let reopened = launch(keepLibrary: true)
        tap("folder-tile-Destination", in: reopened)
        tap("folder-tile-Renamed School", in: reopened)
        tap("note-tile-Welcome to MB Notes", in: reopened)
        XCTAssertTrue(reopened.images["page-surface-1"].waitForExistence(timeout: 10))
    }

    func testSelectionMovesNotesFromDifferentFoldersIntoOneDestination() {
        let app = launch(layout: "list")
        createQuickNote(in: app)
        enterText("Mixed parent move preserves this note", in: app)
        tap("editor-back", in: app)
        createFolder("Combined", in: app)
        tap("library-options-button", in: app)
        tap("library-select-button", in: app)
        let quick = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-row-Note ")).firstMatch
        XCTAssertTrue(quick.waitForExistence(timeout: 10))
        quick.tap()
        tap("note-row-Welcome to MB Notes", in: app)
        XCTAssertTrue(app.staticTexts["2 Selected"].exists)
        tap("library-selection-move", in: app)
        tap("move-destination-Combined", in: app)
        tap("library-selection-done", in: app)
        tap("folder-row-Combined", in: app)
        XCTAssertTrue(app.buttons["note-row-Welcome to MB Notes"].waitForExistence(timeout: 10))
        XCTAssertTrue(quick.exists)
        capture("Mixed parent selection moved into one folder", in: app)
        quick.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Mixed parent move preserves this note")
    }

    func testNoteObjectDuplicateArrangeDeleteAndUndoUseMore() {
        let app = launch()
        createQuickNote(in: app)
        exerciseObjectActions(in: app, prefix: "editor", stickerButton: "editor-stickers")
        tap("editor-back", in: app)
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        expectStickers(2, in: app)
        capture("Note object changes survive reopening", in: app)
    }

    func testWhiteboardObjectDuplicateArrangeDeleteAndUndoUseMore() {
        let app = launch()
        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        exerciseObjectActions(in: app, prefix: "whiteboard", stickerButton: "whiteboard-stickers")
        tap("whiteboard-back", in: app)
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        expectStickers(2, in: app)
        capture("Whiteboard object changes survive reopening", in: app)
    }

    func testPageReorderAndDoneHaveSeparateActions() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Original first page", in: app)
        tap("editor-pages", in: app)
        tap("pages-add", in: app)
        tap("pages-reorder", in: app)
        XCTAssertEqual(app.buttons["pages-reorder"].label, "Finish Reordering")
        checkControls(["pages-done", "pages-add"], in: app)
        capture("Pages reordering preserves a separate Done action", in: app)
        tap("pages-reorder", in: app)
        let second = app.buttons["pages-row-2"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        second.press(forDuration: 0.7)
        tap("Move to Start", in: app)
        tap("pages-done", in: app)
        XCTAssertFalse(app.buttons["pages-done"].exists)
        tap("editor-pages", in: app)
        tap("pages-row-2", in: app)
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Original first page")
        XCTAssertTrue(app.buttons["editor-pages"].label.contains("Page 2 of 2"))
        capture("Actual text page moved to second position", in: app)
    }

    func testAISetupAndEmptyRecordingsCloseBackToSavedNote() {
        let app = launch(extraArguments: ["-ai.backend", "off"])
        createQuickNote(in: app)
        enterText("Inspector setup keeps note content", in: app)
        tap("editor-more", in: app)
        tap("editor-inspector", in: app)
        XCTAssertTrue(app.staticTexts["No Recordings"].waitForExistence(timeout: 5))
        checkControls(["recordings-start", "inspector-done"], in: app)
        tap("AI", in: app)
        tap("ai-setup", in: app)
        XCTAssertTrue(app.navigationBars["AI"].waitForExistence(timeout: 5))
        capture("AI setup reached from the note inspector", in: app)
        tap("ai-settings-done", in: app)
        XCTAssertTrue(app.staticTexts["AI Is Off"].waitForExistence(timeout: 5))
        tap("inspector-done", in: app)
        XCTAssertTrue(app.buttons["inspector-done"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Inspector setup keeps note content")
    }

    func testTextColorSizeAndAlignmentPersistAfterRestart() {
        let app = launch()
        createQuickNote(in: app)
        let content = "Saved formatting\nSecond line\nThird line"
        enterText(content, in: app, closeKeyboard: false)
        let text = app.textViews["note-text-editor"]
        let originalHeight = text.frame.height
        tap("text-format-color", in: app)
        capture("Text color palette above the keyboard", in: app)
        let colors = ["Black", "Gray", "Violet", "Blue", "Teal", "Green", "Orange", "Red", "Pink", "Brown"]
        func checkPalette() {
            checkControls(colors, in: app)
            for name in colors {
                let choice = app.buttons[name].firstMatch
                XCTAssertGreaterThanOrEqual(choice.frame.width, 44, "\(name) needs a usable tap target")
                XCTAssertGreaterThanOrEqual(choice.frame.height, 44, "\(name) needs a usable tap target")
            }
        }
        checkPalette()
        tap("Pink", in: app)
        XCTAssertTrue(app.buttons["Pink"].waitForNonExistence(timeout: 5), "Choosing a color must dismiss its menu")
        XCTAssertTrue(app.keyboards.firstMatch.exists, "Color changes must preserve the typing session")
        XCUIDevice.shared.orientation = .landscapeLeft
        tap("text-format-color", in: app)
        checkPalette()
        capture("Landscape color palette with all ten usable choices", in: app)
        tap("Black", in: app)
        XCTAssertTrue(app.buttons["Black"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertEqual(app.buttons["text-format-color"].value as? String, "Black")
        checkControls(["text-format-color", "text-format-done"], in: app)
        capture("Dark landscape formatting strip after selecting Black", in: app)
        tap("text-format-color", in: app)
        tap("Pink", in: app)
        XCTAssertTrue(app.buttons["Pink"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCUIDevice.shared.orientation = .portrait
        tap("text-format-alignment", in: app)
        tap("Right", in: app)
        tap("text-format-larger", in: app)
        tap("text-format-larger", in: app)
        XCTAssertEqual(app.buttons["text-format-color"].value as? String, "Pink")
        XCTAssertEqual(app.buttons["text-format-alignment"].value as? String, "Right")
        XCTAssertGreaterThan(text.frame.height, originalHeight)
        finishTyping(in: app)
        capture("Pink right-aligned text with increased size", in: app)
        tap("editor-back", in: app)
        app.terminate()

        let reopened = launch(keepLibrary: true)
        let note = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        tap("editor-mode-text", in: reopened)
        let savedText = reopened.textViews["note-text-editor"]
        XCTAssertTrue(savedText.waitForExistence(timeout: 5))
        savedText.tap()
        XCTAssertTrue(reopened.buttons["text-format-done"].waitForExistence(timeout: 5))
        XCTAssertEqual(savedText.value as? String, content)
        XCTAssertEqual(reopened.buttons["text-format-color"].value as? String, "Pink")
        XCTAssertEqual(reopened.buttons["text-format-alignment"].value as? String, "Right")
        XCTAssertGreaterThan(savedText.frame.height, originalHeight)
        finishTyping(in: reopened)
        capture("Saved text formatting after app restart", in: reopened)
    }

    private func createFolder(_ name: String, in app: XCUIApplication) {
        tap("library-add-button", in: app)
        tap("create-folder", in: app)
        let field = app.textFields["folder-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        tap("folder-create", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "The folder creation form must close before another library action")
        XCTAssertTrue(app.buttons["folder-create"].waitForNonExistence(timeout: 10))
        let createdFolder = app.buttons.matching(NSPredicate(
            format: "identifier == %@ OR identifier == %@", "folder-row-" + name, "folder-tile-" + name
        )).firstMatch
        XCTAssertTrue(createdFolder.waitForExistence(timeout: 10), "Creating a folder must add the named folder to the library")
        XCTAssertTrue(app.buttons["library-add-button"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library-add-button"].isHittable)
    }

    private func openSettings(in app: XCUIApplication) {
        tap("library-options-button", in: app)
        tap("library-settings-button", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func showSidebarFolder(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let folder = app.descendants(matching: .any)["sidebar-folder-" + name].firstMatch
        if !folder.isHittable {
            let back = app.navigationBars.buttons["Folders"].firstMatch
            if back.isHittable { back.tap() } else { tap("Show Sidebar", in: app) }
        }
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        XCTAssertTrue(folder.isHittable)
        return folder
    }

    private func openSearch(in app: XCUIApplication) -> XCUIElement {
        let search = app.searchFields.firstMatch
        if !search.isHittable {
            let button = app.buttons["Search"].firstMatch
            if button.isHittable { button.tap() } else { app.swipeDown() }
        }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
        search.tap()
        return search
    }

    private func exerciseObjectActions(in app: XCUIApplication, prefix: String, stickerButton: String) {
        func openObjectMenu() {
            tap(prefix + "-more", in: app)
            if prefix == "editor" { tap("editor-selected-object", in: app) }
        }
        tap(stickerButton, in: app)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        focusForTyping(search, in: app)
        search.typeText("Fire")
        tap("Fire", in: app)
        expectStickers(1, in: app)
        openObjectMenu()
        tap(prefix + "-selection-duplicate", in: app)
        expectStickers(2, in: app)
        openObjectMenu()
        tap("Arrange", in: app)
        tap("Send to Back", in: app)
        expectStickers(2, in: app)
        let selected = app.images.matching(identifier: "sticker-emoji-fire").matching(NSPredicate(format: "selected == true")).firstMatch
        XCTAssertTrue(selected.exists)
        XCTAssertEqual(selected.value as? String, "Layer 1 of 2")
        capture(prefix + " object duplicated and sent behind the original", in: app)
        openObjectMenu()
        tap("Arrange", in: app)
        tap("Bring to Front", in: app)
        XCTAssertEqual(selected.value as? String, "Layer 2 of 2")
        openObjectMenu()
        tap(prefix + "-selection-delete", in: app)
        expectStickers(1, in: app)
        tap(prefix + "-undo", in: app)
        expectStickers(2, in: app)
        capture(prefix + " deleted object restored through undo", in: app)
    }

    private func expectStickers(_ count: Int, in app: XCUIApplication) {
        let stickers = app.images.matching(identifier: "sticker-emoji-fire")
        let updated = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in stickers.count == count }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 5), .completed, "The actual canvas must contain \(count) Fire stickers")
    }
}
