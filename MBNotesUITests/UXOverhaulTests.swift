import XCTest
import UIKit

/// Runs on the compact phone and again on iPad in the optimized Gala gate.
final class UXOverhaulTests: UIInteractionTestCase {
    func testLightLibraryPaperPagesAndSettings() {
        let app = launch(extraArguments: ["-appearance", "light"])
        checkControls(["new-note-button", "library-add-button", "library-options-button"], in: app)
        capture("Light populated All Notes and sidebar portrait", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        checkControls(["new-note-button", "library-add-button", "library-options-button"], in: app)
        capture("Light populated All Notes and sidebar landscape", in: app)
        XCUIDevice.shared.orientation = .portrait
        createQuickNote(in: app)
        enterText("Light appearance keeps paper readable", in: app)
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
        checkControls(["editor-mode-view", "editor-mode-pen", "editor-mode-text", "editor-mode-select", "editor-more"], in: app)
        tap("editor-more", in: app)
        tap("Paper…", in: app)
        capture("Light Paper chooser", in: app)
        scrollToAndTap("Cornell Notes", in: app)
        tap("Apply", in: app)
        XCTAssertEqual(app.images["page-surface-1"].value as? String, "Cornell Notes")
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Light appearance keeps paper readable")
        capture("Light editor selected tools and actual Cornell paper", in: app)
        tap("editor-pages", in: app)
        capture("Light Pages sheet", in: app)
        tap("pages-done", in: app)
        tap("editor-back", in: app)
        tap("library-options-button", in: app)
        tap("library-settings-button", in: app)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture("Light Settings reached from visible library More", in: app)
        let matchIconRow = app.switches["settings-match-icon"]
        XCTAssertTrue(matchIconRow.waitForExistence(timeout: 5))
        // SwiftUI exposes the labeled row as a Switch too. Its center is label
        // text; the descendant is the actual native switch control.
        let matchIcon = matchIconRow.descendants(matching: .switch).firstMatch
        XCTAssertTrue(matchIcon.waitForExistence(timeout: 5))
        XCTAssertTrue(matchIcon.isHittable)
        XCTAssertTrue(matchIconRow.frame.contains(matchIcon.frame))
        XCTAssertTrue(interactionWindow(in: app).frame.contains(matchIcon.frame))
        func expectMatchIcon(_ value: String) {
            let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: matchIcon)
            XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed,
                           "The original switch tap must update Match App Icon to Theme")
        }
        if matchIcon.value as? String == "0" { matchIcon.tap() }
        expectMatchIcon("1")
        matchIcon.tap()
        expectMatchIcon("0")
        matchIcon.tap()
        expectMatchIcon("1")
        XCTAssertFalse(app.alerts["Couldn't Change App Icon"].exists)
        capture("Match App Icon setting after native control taps", in: app)
        tap("Done", in: app)
        XCTAssertTrue(app.buttons["new-note-button"].waitForExistence(timeout: 5))
    }

    func testVisibleCreationMenuCreatesNotebookWhiteboardAndFolder() {
        let app = launch()
        checkControls(["new-note-button", "library-add-button", "library-options-button"], in: app)
        tap("library-add-button", in: app)
        checkControls(["create-notebook", "create-whiteboard", "create-folder", "import-files"], in: app)
        capture("Visible library creation actions", in: app)
        tap("create-notebook", in: app)
        let notebookName = app.textFields["notebook-name-field"]
        XCTAssertTrue(notebookName.waitForExistence(timeout: 5))
        notebookName.tap()
        notebookName.typeText("UX notebook")
        tap("notebook-create", in: app)
        XCTAssertTrue(app.images["page-surface-1"].waitForExistence(timeout: 15))
        tap("editor-back", in: app)
        XCTAssertTrue(app.buttons["note-tile-UX notebook"].waitForExistence(timeout: 10))

        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        checkControls(["whiteboard-back", "whiteboard-mode-text", "whiteboard-more"], in: app)
        tap("whiteboard-mode-text", in: app)
        app.scrollViews["whiteboard-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35)).tap()
        let boardText = app.textViews["note-text-editor"]
        XCTAssertTrue(boardText.waitForExistence(timeout: 5))
        boardText.typeText("Whiteboard created from visible menu")
        finishTyping(in: app)
        tap("whiteboard-back", in: app)
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        XCTAssertTrue(boardText.waitForExistence(timeout: 5))
        XCTAssertEqual(boardText.value as? String, "Whiteboard created from visible menu")
        capture("Whiteboard content after reopen", in: app)
        tap("whiteboard-back", in: app)

        tap("library-add-button", in: app)
        tap("create-folder", in: app)
        let folderName = app.textFields["folder-name-field"]
        XCTAssertTrue(folderName.waitForExistence(timeout: 5))
        folderName.tap()
        folderName.typeText("UX folder")
        tap("folder-create", in: app)
        XCTAssertTrue(app.buttons["folder-tile-UX folder"].waitForExistence(timeout: 10))
        capture("Created notebook whiteboard and folder", in: app)
    }

    func testListSelectionSelectsWithoutOpeningNotesOrFolders() {
        let app = launch(layout: "list")
        createQuickNote(in: app)
        enterText("List selection keeps this note closed", in: app)
        tap("editor-back", in: app)
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-row-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        createQuickNote(in: app)
        tap("editor-more", in: app)
        tap("Rename…", in: app)
        replaceText(in: app.alerts["Rename"].textFields.firstMatch, with: "A")
        app.alerts["Rename"].buttons["Rename"].tap()
        tap("editor-back", in: app)
        let empty = app.buttons["note-row-A"]
        XCTAssertTrue(empty.waitForExistence(timeout: 10))
        tap("library-options-button", in: app)
        tap("library-select-button", in: app)
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(note.isSelected)
        XCTAssertFalse(app.buttons["editor-back"].exists)
        XCTAssertTrue(app.staticTexts["1 Selected"].exists)
        XCTAssertGreaterThan(empty.frame.width, 200, "A short note row must fill the available list width")
        empty.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(empty.isSelected, "Trailing whitespace must select the empty short-title note")
        XCTAssertFalse(app.buttons["editor-back"].exists)
        XCTAssertTrue(app.staticTexts["2 Selected"].exists)
        let folder = app.buttons["folder-row-School"]
        folder.tap()
        XCTAssertTrue(folder.isSelected)
        let status = app.staticTexts["library-selection-status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "3 Selected")
        let statusFont = UIFont.preferredFont(forTextStyle: .footnote)
        let fullLabelWidth = ("3 Selected" as NSString).size(withAttributes: [.font: statusFont]).width
        XCTAssertGreaterThanOrEqual(status.frame.width, fullLabelWidth - 1,
                                   "The complete selected count must fit without truncation")
        XCTAssertLessThanOrEqual(status.frame.height, statusFont.lineHeight + 4,
                                "The selected count must occupy one line")
        let move = app.buttons["library-selection-move"].firstMatch
        let delete = app.buttons["library-selection-delete"].firstMatch
        for button in [move, delete] {
            XCTAssertTrue(button.isHittable)
            XCTAssertTrue(button.isEnabled)
            // CGRect can report an exact 44-point target as 43.99999999999999.
            XCTAssertGreaterThanOrEqual(button.frame.width, 44 - 0.01)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44 - 0.01)
            XCTAssertFalse(button.frame.intersects(status.frame), "Selection status must not overlap actions")
        }
        XCTAssertTrue(interactionWindow(in: app).frame.contains(status.frame))
        XCTAssertTrue(app.buttons["library-selection-done"].exists, "Selecting a folder must not navigate into it")
        capture("List selection selects notes and folders", in: app)
        folder.tap()
        XCTAssertFalse(folder.isSelected)
        XCTAssertEqual(status.label, "2 Selected")
        empty.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertFalse(empty.isSelected)
        XCTAssertEqual(status.label, "1 Selected")
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(note.isSelected)
        XCTAssertEqual(status.label, "Select Items")
        XCTAssertFalse(move.isEnabled)
        XCTAssertFalse(delete.isEnabled)
        capture("Cleared list selection restores the full status and disables actions", in: app)
        tap("library-selection-done", in: app)
        XCTAssertTrue(status.waitForNonExistence(timeout: 5))
        empty.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let title = app.buttons["editor-title-menu"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "A")
        XCTAssertTrue(app.images["page-surface-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textViews["note-text-editor"].exists, "The short note must reopen with its original empty content")
        capture("Short empty note opened from list row whitespace", in: app)
        tap("editor-back", in: app)
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "List selection keeps this note closed")
    }

    func testRecentsRenameCommitsAndAllNotesIncludesNestedNotebook() {
        let app = launch()
        let nested = app.buttons["note-tile-Welcome to MB Notes"]
        XCTAssertTrue(nested.waitForExistence(timeout: 10), "All Notes must include the notebook inside School")
        nested.tap()
        XCTAssertTrue(app.images["page-surface-1"].waitForExistence(timeout: 10))
        tap("editor-back", in: app)
        createQuickNote(in: app)
        enterText("Rename in Recents preserves content", in: app)
        tap("editor-back", in: app)
        app.terminate()

        let recents = launch(keepLibrary: true)
        selectCollection("library-navigation-recents", in: recents)
        XCTAssertTrue(recents.navigationBars["Recents"].waitForExistence(timeout: 5))
        let row = recents.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "recent-note-Note ")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 0.7)
        tap("Rename", in: recents)
        replaceText(in: recents.alerts["Rename"].textFields.firstMatch, with: "Renamed in Recents")
        recents.alerts.buttons["Rename"].tap()
        let renamed = recents.buttons["recent-note-Renamed in Recents"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 10))
        capture("Recents rename committed", in: recents)
        renamed.tap()
        XCTAssertTrue(recents.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(recents.textViews["note-text-editor"].value as? String, "Rename in Recents preserves content")
        tap("editor-back", in: recents)
        recents.terminate()
        let reopened = launch(keepLibrary: true)
        selectCollection("library-navigation-all", in: reopened)
        XCTAssertTrue(reopened.buttons["note-tile-Renamed in Recents"].waitForExistence(timeout: 10))
    }

    func testEditorControlsAndTypingSurviveRotationAndRestart() {
        let app = launch()
        createQuickNote(in: app)
        let controls = ["editor-back", "editor-mode-view", "editor-mode-pen", "editor-mode-text", "editor-mode-select", "editor-pages", "editor-stickers", "editor-insert", "editor-more"]
        checkControls(controls, in: app)
        for mode in ["pen", "select", "view"] { chooseModeAtEdge("editor-mode-" + mode, in: app) }
        capture("Portrait editor tools and actual paper", in: app)
        enterText("Typed while rotating the editor", in: app, closeKeyboard: false)
        XCUIDevice.shared.orientation = .landscapeLeft
        checkControls(["text-format-done"], in: app)
        expectUsableLandscapeTyping(in: app)
        checkControls(["editor-back", "editor-undo", "editor-redo", "editor-more"], in: app)
        tap("editor-more", in: app)
        let fit = app.buttons["Fit Page"]
        XCTAssertTrue(fit.waitForExistence(timeout: 5))
        // Dismiss the menu through its outside canvas area while typing.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.25)).tap()
        XCTAssertTrue(fit.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        XCTAssertEqual(app.textViews.matching(identifier: "note-text-editor").count, 1)
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Typed while rotating the editor")
        expectUsableLandscapeTyping(in: app)
        capture("Landscape text controls above keyboard", in: app)
        finishTyping(in: app)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Typed while rotating the editor")
        checkControls(controls, in: app)
        tap("editor-more", in: app)
        tap("Fit Page", in: app)
        XCTAssertFalse(app.buttons["Fit Page"].exists)
        expectPaperCentered(in: app)
        capture("Landscape editor after keyboard and menu dismissal", in: app)
        tap("editor-back", in: app)
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
        let reopened = launch(keepLibrary: true)
        let note = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        XCTAssertTrue(reopened.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.textViews["note-text-editor"].value as? String, "Typed while rotating the editor")
        checkControls(controls, in: reopened)
    }

    func testPageDirectionAndShareAreAvailableThroughMore() {
        let app = launch()
        createQuickNote(in: app)
        enterText("Direction and sharing retain this text", in: app)
        tap("editor-insert", in: app)
        tap("Page After This One", in: app)
        tap("editor-more", in: app)
        tap("editor-page-direction", in: app)
        tap("Continuous", in: app)
        XCTAssertFalse(app.buttons["Continuous"].exists)
        let secondPage = app.images["page-surface-2"]
        XCTAssertTrue(secondPage.waitForExistence(timeout: 5))
        app.scrollViews["note-canvas"].swipeDown()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Direction and sharing retain this text")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5),
                      "Page navigation in View mode must keep the typing keyboard dismissed")
        tap("editor-more", in: app)
        tap("editor-share", in: app)
        checkControls(["PDF", "PDF with Transcripts", "MB Notes File"], in: app)
        capture("Share formats reached through More", in: app)
        // A short phone's menu can cover the canvas. The Back location remains
        // outside the popup; the first tap dismisses it, the next closes the note.
        let back = app.buttons["editor-back"]
        XCTAssertTrue(back.exists)
        XCTAssertTrue(interactionWindow(in: app).frame.contains(back.frame))
        interactionWindow(in: app).coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: back.frame.midX - interactionWindow(in: app).frame.minX, dy: back.frame.midY - interactionWindow(in: app).frame.minY)).tap()
        XCTAssertTrue(app.buttons["MB Notes File"].waitForNonExistence(timeout: 5))
        tap("editor-back", in: app)
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        note.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        let paper = app.images["page-surface-1"]
        let canvas = app.scrollViews["note-canvas"]
        canvas.swipeUp()
        XCTAssertTrue(app.images["page-surface-2"].waitForExistence(timeout: 5))
        XCTAssertLessThan(paper.frame.midY, app.images["page-surface-2"].frame.midY, "Continuous direction must survive reopening")
    }

    func testDrawingKeepsActionsAndSavedInkThroughUndoAndRestart() {
        let app = launch()
        createQuickNote(in: app)
        tap("editor-mode-pen", in: app)
        let ink = app.images["note-ink"].firstMatch
        XCTAssertTrue(ink.waitForExistence(timeout: 5))
        let canvas = app.scrollViews["note-canvas"]
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.4)), withVelocity: 150, thenHoldForDuration: 0.1)
        expectInkCount(1, element: ink)
        let undo = app.buttons["editor-undo"]
        let committed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: undo)
        XCTAssertEqual(XCTWaiter.wait(for: [committed], timeout: 10), .completed)
        checkControls(["editor-back", "editor-undo", "editor-more", "editor-pages", "editor-stickers", "editor-insert", "editor-drawing-done"], in: app)
        capture("Portrait drawing retains history and document actions", in: app)
        undo.press(forDuration: 0.1)
        expectInkCount(0, element: ink)
        tap("editor-redo", in: app)
        expectInkCount(1, element: ink)
        XCUIDevice.shared.orientation = .landscapeLeft
        checkControls(["editor-back", "editor-undo", "editor-more", "editor-pages", "editor-stickers", "editor-insert", "editor-drawing-done"], in: app)
        tap("editor-more", in: app)
        tap("Fit Page", in: app)
        XCTAssertFalse(app.buttons["Fit Page"].exists)
        expectInkCount(1, element: ink)
        capture("Landscape drawing actions and fitted ink", in: app)
        tap("editor-drawing-done", in: app)
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
        tap("editor-back", in: app)
        app.terminate()
        XCUIDevice.shared.orientation = .portrait
        let reopened = launch(keepLibrary: true)
        let note = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.tap()
        let savedInk = reopened.images["note-ink"].firstMatch
        XCTAssertTrue(savedInk.waitForExistence(timeout: 10))
        expectInkCount(1, element: savedInk)
        capture("Saved drawing after app restart", in: reopened)
        tap("editor-undo", in: reopened)
        expectInkCount(0, element: savedInk)
        tap("editor-redo", in: reopened)
        expectInkCount(1, element: savedInk)
    }


    func testWhiteboardControlsAndKeyboardSurviveRotation() {
        let app = launch()
        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        let controls = ["whiteboard-back", "whiteboard-mode-view", "whiteboard-mode-pen", "whiteboard-mode-text", "whiteboard-mode-select", "whiteboard-stickers", "whiteboard-origin", "whiteboard-more"]
        checkControls(controls, in: app)
        for mode in ["pen", "select", "view"] { chooseModeAtEdge("whiteboard-mode-" + mode, in: app) }
        tap("whiteboard-more", in: app)
        tap("Rename", in: app)
        replaceText(in: app.alerts["Rename Whiteboard"].textFields.firstMatch,
                    with: "Whiteboard toolbar verification with a long name")
        app.alerts.buttons["Rename"].tap()
        tap("whiteboard-mode-text", in: app)
        app.scrollViews["whiteboard-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        let text = app.textViews["note-text-editor"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.typeText("Whiteboard text in landscape")
        checkControls(["whiteboard-back", "whiteboard-more", "whiteboard-undo"], in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        expectUsableLandscapeTyping(in: app, whiteboard: true)
        capture("Landscape whiteboard text keyboard", in: app)
        let more = app.buttons["whiteboard-more"]
        XCTAssertGreaterThanOrEqual(more.frame.width, 44)
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        tap("whiteboard-more", in: app)
        let fingerDrawing = app.buttons["Draw with Finger"]
        XCTAssertTrue(fingerDrawing.waitForExistence(timeout: 5))
        XCTAssertTrue(fingerDrawing.isHittable)
        XCTAssertTrue(fingerDrawing.isSelected)
        capture("Whiteboard typing header opens its actual menu", in: app)
        fingerDrawing.tap()
        XCTAssertTrue(fingerDrawing.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists,
                      "Using the compact header menu must preserve the active text keyboard")
        XCTAssertEqual(text.value as? String, "Whiteboard text in landscape")
        expectUsableLandscapeTyping(in: app, whiteboard: true)
        finishTyping(in: app)
        XCTAssertEqual(text.value as? String, "Whiteboard text in landscape")
        let heading = app.descendants(matching: .any).matching(identifier: "editor-navigation-title").firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, "Whiteboard toolbar verification with a long name")
        checkControls(controls, in: app)
        tap("whiteboard-mode-pen", in: app)
        checkControls(["whiteboard-back", "whiteboard-more", "whiteboard-stickers", "whiteboard-origin", "whiteboard-drawing-done"], in: app)
        capture("Landscape whiteboard drawing actions", in: app)
        tap("whiteboard-drawing-done", in: app)
        XCTAssertTrue(app.buttons["whiteboard-mode-view"].isSelected)
        tap("whiteboard-back", in: app)
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Whiteboard text in landscape")
    }

    func testLargeTextLibraryCreatesAndOpensNoteInList() {
        let app = launch(extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        checkControls(["new-note-button", "library-add-button", "library-options-button"], in: app)
        XCTAssertTrue(app.buttons["folder-row-School"].waitForExistence(timeout: 10), "Accessibility text sizes should use readable list rows")
        capture("Accessibility text size library", in: app)
        tap("folder-row-School", in: app)
        let folderActions = app.buttons["library-folder-actions"].firstMatch
        XCTAssertTrue(folderActions.waitForExistence(timeout: 5))
        XCTAssertTrue(folderActions.isHittable)
        XCTAssertEqual(folderActions.value as? String, "School")
        XCTAssertGreaterThanOrEqual(folderActions.frame.height, 44 - 0.01)
        XCTAssertTrue(interactionWindow(in: app).frame.contains(folderActions.frame))
        let folderBar = app.navigationBars["School"]
        for button in folderBar.buttons.allElementsBoundByIndex where button.isHittable {
            guard button.identifier != "library-folder-actions", button.label != "Folder Actions" else { continue }
            XCTAssertFalse(folderActions.frame.intersects(button.frame),
                           "The large-text folder title must not overlap \(button.label)")
        }
        capture("Accessibility text size folder title and native navigation", in: app)
        folderActions.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)).tap()
        tap("Rename", in: app)
        let rename = app.alerts["Rename"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        XCTAssertEqual(rename.textFields.firstMatch.value as? String, "School")
        rename.buttons["Cancel"].tap()
        XCTAssertTrue(rename.waitForNonExistence(timeout: 5))
        let back = folderBar.buttons["All Notes"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.buttons["folder-row-School"].waitForExistence(timeout: 5))
        createQuickNote(in: app)
        checkControls(["editor-back", "editor-more", "editor-mode-view"], in: app)
        let modes = app.scrollViews["editor-mode-row"]
        let select = app.buttons["editor-mode-select"]
        if modes.exists {
            modes.swipeLeft()
        }
        chooseModeAtEdge("editor-mode-select", in: app)
        XCTAssertTrue(select.isSelected)
        if modes.exists {
            modes.swipeRight()
        }
        checkControls(["editor-mode-text"], in: app)
        capture("Accessibility text size editor controls", in: app)
        enterText("Large text library opens saved notes", in: app, closeKeyboard: false)
        capture("Accessibility text size keyboard and formatting", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-row-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertTrue(note.isHittable)
        note.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Large text library opens saved notes")
    }

    private func selectCollection(_ identifier: String, in app: XCUIApplication) {
        let row = app.descendants(matching: .any)[identifier].firstMatch
        if !(row.exists && row.isHittable) {
            let back = app.navigationBars.buttons["Folders"].firstMatch
            if back.exists && back.isHittable { back.tap() }
            else { tap("Show Sidebar", in: app) }
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed)
        row.tap()
    }
}
