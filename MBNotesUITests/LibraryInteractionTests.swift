import XCTest

final class LibraryInteractionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func blankSpace(in app: XCUIApplication) -> XCUICoordinate {
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ OR identifier BEGINSWITH %@", "note-tile-", "folder-tile-"))
            .allElementsBoundByIndex.filter(\.isHittable)
        let scroll = app.scrollViews.firstMatch.frame.intersection(interactionWindow(in: app).frame)
        let top = max(scroll.minY, app.navigationBars.firstMatch.frame.maxY) + 8
        let bottomToolbars = app.toolbars.allElementsBoundByIndex.filter {
            $0.isHittable && $0.frame.minY > interactionWindow(in: app).frame.midY
        }
        let controlsTop = bottomToolbars.map(\.frame.minY).min() ?? (interactionWindow(in: app).frame.maxY - 90)
        let bottom = min(scroll.maxY, controlsTop) - 12
        let available = CGRect(x: scroll.minX + 12, y: top, width: max(0, scroll.width - 24), height: max(0, bottom - top))
        // On SE the only blank space may be the unused second gallery column.
        // Pick a real gap inside the scroll view, rather than assuming one below every item.
        for y in [0.5, 0.65, 0.35, 0.8] {
            for x in [0.8, 0.5, 0.2] {
                let point = CGPoint(x: available.minX + available.width * x, y: available.minY + available.height * y)
                if available.contains(point), !items.contains(where: { $0.frame.insetBy(dx: -8, dy: -8).contains(point) }) {
                    return interactionWindow(in: app).coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x - interactionWindow(in: app).frame.minX, dy: point.y - interactionWindow(in: app).frame.minY))
                }
            }
        }
        XCTFail("The fixture needs actual blank library space inside the content viewport")
        return interactionWindow(in: app).coordinate(withNormalizedOffset: .zero)
    }

    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-ApplePersistenceIgnoreState", "YES", "-libraryLayout", "gallery", "-sidebarSelection", "library", "-folderPath", "", "-showSettings", "NO", "-showTheme", "NO", "-fingerDrawing", "YES"]
        app.launch()
        return app
    }

    private func creationMenuItem(_ id: String, title: String, in app: XCUIApplication) -> XCUIElement {
        // Native dialog rows can expose a nested button with the same identifier.
        // Resolve the row explicitly, without matching a similarly named library action.
        let menu = app.sheets["Create"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        let item = menu.buttons["library-background-create-" + id].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "The native creation menu must offer \(title)")
        XCTAssertEqual(item.label, title)
        XCTAssertTrue(item.isHittable)
        return item
    }

    private func dismissCreationMenu(in app: XCUIApplication, outside: XCUICoordinate) {
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            // This native popover has no Cancel row. Its obscured library elements
            // have no valid AX hit point, so use the blank coordinate measured
            // before presentation and prove it lies outside the visible commands.
            let menu = app.sheets["Create"].firstMatch
            XCTAssertTrue(menu.exists)
            let menuBounds = menu.frame
            XCTAssertFalse(menuBounds.isEmpty)
            XCTAssertTrue(interactionWindow(in: app).frame.contains(outside.screenPoint))
            XCTAssertFalse(menuBounds.contains(outside.screenPoint))
            outside.tap()
        }
        XCTAssertTrue(app.buttons["library-background-create-folder"].firstMatch.waitForNonExistence(timeout: 5))
    }

    func testNewNoteLongPressDoesNotCrash() {
        let app = launch()
        let compose = app.buttons["new-note-button"]
        XCTAssertTrue(compose.waitForExistence(timeout: 10))
        compose.press(forDuration: 0.1)
        let back = app.buttons["editor-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        back.tap()
        let note = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        note.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts["Rename"].waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
    }

    func testEmptySpaceCreationMenuAndFolderTitleMenu() {
        let app = launch()
        XCTAssertTrue(app.buttons["folder-tile-School"].waitForExistence(timeout: 10))
        blankSpace(in: app).press(forDuration: 1)
        creationMenuItem("folder", title: "New Folder", in: app).tap()
        XCTAssertTrue(app.navigationBars["New Folder"].waitForExistence(timeout: 5))
        let name = "Created from library background"
        let field = app.textFields["folder-name-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(name)
        app.buttons["folder-create"].tap()
        XCTAssertTrue(app.navigationBars["New Folder"].waitForNonExistence(timeout: 5))
        let folder = app.buttons["folder-tile-" + name]
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5))
        let actions = app.buttons["Folder Actions"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.tap()
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Customize…"].exists)
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["Rename"].tap()
        let rename = app.alerts["Rename"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        rename.buttons["Cancel"].tap()
        XCTAssertTrue(rename.waitForNonExistence(timeout: 5))
        let back = app.navigationBars[name].buttons["All Notes"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        XCTAssertTrue(back.isHittable)
        back.tap()
        XCTAssertTrue(app.navigationBars["All Notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(folder.waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments.append("-uiTestingKeepLibrary")
        app.launch()
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        folder.tap()
        XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 5),
                      "Creating from background actions must save the named folder across restart")
    }

    func testBackgroundCommandsOpenTheirCorrectEditors() {
        let notebook = launch()
        XCTAssertTrue(notebook.buttons["folder-tile-School"].waitForExistence(timeout: 10))
        blankSpace(in: notebook).press(forDuration: 0.7)
        creationMenuItem("notebook", title: "New Notebook…", in: notebook).tap()
        let name = notebook.textFields["notebook-name-field"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertTrue(notebook.buttons["notebook-create"].exists)
        notebook.buttons["Cancel"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
        notebook.terminate()

        let whiteboard = launch()
        XCTAssertTrue(whiteboard.buttons["folder-tile-School"].waitForExistence(timeout: 10))
        blankSpace(in: whiteboard).press(forDuration: 0.7)
        creationMenuItem("whiteboard", title: "New Whiteboard", in: whiteboard).tap()
        XCTAssertTrue(whiteboard.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        XCTAssertTrue(whiteboard.buttons["whiteboard-mode-text"].isHittable)
        whiteboard.buttons["whiteboard-back"].tap()
        let board = whiteboard.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        whiteboard.terminate()

        let note = launch()
        XCTAssertTrue(note.buttons["folder-tile-School"].waitForExistence(timeout: 10))
        blankSpace(in: note).press(forDuration: 0.7)
        // The command's identifier distinguishes it from the library's compose button.
        let newNote = creationMenuItem("note", title: "New Note", in: note)
        newNote.tap()
        XCTAssertTrue(note.images["page-surface-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(note.buttons["editor-mode-text"].isHittable)
        note.buttons["editor-back"].tap()
        let saved = note.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
    }

    func testWhiteboardCreationAndInkHistoryOnReopen() {
        let app = launch()
        XCTAssertTrue(app.buttons["new-note-button"].waitForExistence(timeout: 10))
        app.buttons["library-add-button"].tap()
        app.buttons["create-whiteboard"].tap()
        let pen = app.buttons["whiteboard-mode-pen"]
        XCTAssertTrue(pen.waitForExistence(timeout: 10))
        pen.press(forDuration: 0.1)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        let undo = app.buttons["whiteboard-undo"]
        let enabled = NSPredicate(format: "isEnabled == true")
        expectation(for: enabled, evaluatedWith: undo)
        waitForExpectations(timeout: 10)
        undo.press(forDuration: 0.1)
        XCTAssertTrue(app.buttons["whiteboard-redo"].isEnabled)
        app.buttons["whiteboard-back"].tap()
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        let redo = app.buttons["whiteboard-redo"]
        XCTAssertTrue(redo.waitForExistence(timeout: 10))
        XCTAssertTrue(redo.isEnabled)
        redo.press(forDuration: 0.1)
        XCTAssertTrue(app.buttons["whiteboard-undo"].isEnabled)
    }
    func testBlankSpaceMenuKeepsItemsStillAndDoubleTapCreatesNote() {
        let app = launch()
        let folder = app.buttons["folder-tile-School"]
        XCTAssertTrue(folder.waitForExistence(timeout: 10))
        let before = folder.frame
        let blank = blankSpace(in: app)
        blank.press(forDuration: 0.7)
        _ = creationMenuItem("folder", title: "New Folder", in: app)
        _ = creationMenuItem("notebook", title: "New Notebook…", in: app)
        _ = creationMenuItem("whiteboard", title: "New Whiteboard", in: app)
        XCTAssertEqual(folder.frame, before, "blank-space menus must not lift or scale the library")
        let menu = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        menu.name = "Anchored blank-space menu without lifted library"
        menu.lifetime = .keepAlways
        add(menu)
        dismissCreationMenu(in: app, outside: blank)
        XCTAssertFalse(app.buttons["editor-back"].exists, "Dismissing a background menu must leave the test in the library")
        XCTAssertEqual(folder.frame, before)
        blankSpace(in: app).doubleTap()
        XCTAssertTrue(app.buttons["editor-back"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "editor-title-menu", "Note ")).firstMatch.exists,
                      "Double-tapping blank space must open the newly created note")
        let textMode = app.buttons["editor-mode-text"]
        XCTAssertTrue(textMode.waitForExistence(timeout: 5))
        textMode.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: textMode)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).tap()
        let text = app.textViews["note-text-editor"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.typeText("Created by double-tapping actual blank library space")
        let done = app.buttons["text-format-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["editor-back"].tap()
        let notes = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note "))
        XCTAssertTrue(notes.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(notes.count, 1)
        XCTAssertTrue(folder.exists)
        app.terminate()
        app.launchArguments.append("-uiTestingKeepLibrary")
        app.launch()
        XCTAssertTrue(notes.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(notes.count, 1)
        notes.firstMatch.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, "Created by double-tapping actual blank library space")
    }

    func testWhiteboardTextSelectionResizeAndRestart() {
        let app = launch()
        XCTAssertTrue(app.buttons["new-note-button"].waitForExistence(timeout: 10))
        app.buttons["library-add-button"].tap()
        app.buttons["create-whiteboard"].tap()
        let textMode = app.buttons["whiteboard-mode-text"]
        XCTAssertTrue(textMode.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Pan in any direction"].exists)
        for mode in ["view", "pen", "text", "select"] { XCTAssertTrue(app.buttons["whiteboard-mode-" + mode].isHittable) }
        textMode.tap()
        app.scrollViews["whiteboard-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap()
        let text = app.textViews["note-text-editor"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.typeText("Shared board text wraps and survives reopening")
        app.buttons["text-format-done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        app.buttons["whiteboard-mode-select"].tap()
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let handle = app.otherElements["resize-handle-1"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let width = text.frame.width
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -80, dy: 0)), withVelocity: 150, thenHoldForDuration: 0.1)
        XCTAssertLessThan(text.frame.width, width - 40)
        let resized = text.frame.width
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Whiteboard text selected and resized"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["whiteboard-undo"].tap()
        XCTAssertEqual(text.frame.width, width, accuracy: 2)
        app.buttons["whiteboard-redo"].tap()
        app.buttons["whiteboard-back"].tap()
        app.terminate()
        app.launchArguments += ["-uiTestingKeepLibrary"]
        app.launch()
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        board.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Shared board text wraps and survives reopening")
        XCTAssertEqual(text.frame.width, resized, accuracy: 2)
    }

}
