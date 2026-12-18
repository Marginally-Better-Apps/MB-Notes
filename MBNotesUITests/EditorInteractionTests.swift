import XCTest

final class EditorInteractionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-ApplePersistenceIgnoreState", "YES", "-libraryLayout", "gallery", "-sidebarSelection", "library", "-folderPath", "", "-showSettings", "NO", "-showTheme", "NO", "-fingerDrawing", "YES", "-tapUndoGestures", "YES", "-appearance", "dark", "-pageScrollAxis", "horizontal"]
        app.launchArguments += arguments
        app.launchArguments += ["-captureLibraryCreation"]
        app.launch()
        let compose = app.buttons["new-note-button"]
        XCTAssertTrue(compose.waitForExistence(timeout: 30))
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: compose)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        print("Compose frame: \(compose.frame), app: \(interactionWindow(in: app).frame)")
        let launchScreenshot = XCTAttachment(screenshot: app.screenshot())
        launchScreenshot.name = "Library before New Note tap"
        launchScreenshot.lifetime = .keepAlways
        add(launchScreenshot)
        compose.press(forDuration: 0.1)
        XCTAssertTrue(app.buttons["editor-back"].waitForExistence(timeout: 30))
        return app
    }

    private func typeText(_ text: String, in app: XCUIApplication) {
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let point = app.scrollViews["note-canvas"].coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4))
        XCTAssertTrue(paper.frame.contains(point.screenPoint), "Text entry must start on rendered paper")
        let mode = app.buttons["editor-mode-text"]
        XCTAssertTrue(mode.waitForExistence(timeout: 5))
        XCTAssertTrue(mode.isHittable)
        XCTAssertTrue(mode.isEnabled)
        mode.press(forDuration: 0.1)
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: mode)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        point.tap()
        let editor = app.textViews["note-text-editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.typeText(text)
        let done = app.buttons["text-format-done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        XCTAssertTrue(done.isHittable, "Done must be inside the editor's touchable area")
        let keyboardScreenshot = XCTAttachment(screenshot: app.screenshot())
        keyboardScreenshot.name = "Typing controls above keyboard"
        keyboardScreenshot.lifetime = .keepAlways
        add(keyboardScreenshot)
        done.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done must dismiss the typing keyboard before navigation")
        XCTAssertEqual(editor.value as? String, text)
    }

    private func insertPage(in app: XCUIApplication) {
        app.buttons["Insert"].tap()
        app.buttons["Page After This One"].tap()
    }

    func testQuickNoteTapAcrossLaunches() {
        for _ in 0..<3 {
            let app = launch()
            XCTAssertTrue(app.scrollViews["note-canvas"].exists)
            app.terminate()
        }
    }

    private func expectPage(_ number: Int, of count: Int, centeredIn app: XCUIApplication) {
        let pageButton = app.buttons["Page \(number) of \(count)"]
        XCTAssertTrue(pageButton.waitForExistence(timeout: 5))
        let paper = app.images["page-surface-\(number)"]
        XCTAssertTrue(paper.exists)
        let viewport = app.scrollViews["note-canvas"].frame
        let centered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(paper.frame.midX - viewport.midX) <= 2 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [centered], timeout: 5), .completed, "page counter alone does not prove the page is centered")
    }

    func testTextEntryUndoRedoAndRestart() {
        let app = launch()
        typeText("Text survives reopening", in: app)
        app.buttons["editor-mode-view"].tap()
        app.buttons["editor-undo"].tap()
        XCTAssertNotEqual(app.textViews["note-text-editor"].value as? String, "Text survives reopening")
        app.buttons["editor-redo"].tap()
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Text survives reopening")
        app.buttons["editor-back"].tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        tile.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Rename"].waitForExistence(timeout: 5))
        app.buttons["Rename"].tap()
        app.alerts.buttons["Cancel"].tap()
        tile.tap()
        XCTAssertTrue(app.textViews["note-text-editor"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Text survives reopening")
        app.buttons["editor-undo"].tap()
        XCTAssertTrue(app.buttons["editor-redo"].isEnabled)
        app.buttons["editor-back"].tap()
        app.terminate()
        app.launchArguments += ["-uiTestingKeepLibrary"]
        app.launch()
        let reopenedTile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(reopenedTile.waitForExistence(timeout: 10))
        reopenedTile.tap()
        XCTAssertTrue(app.buttons["editor-redo"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["editor-redo"].isEnabled)
        app.buttons["editor-redo"].tap()
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Text survives reopening")
    }

    func testRealPageSwipesLandAtPageCenters() {
        let app = launch()
        // Toolbar groups must fit on a phone, including both edge controls.
        let controls = [app.buttons["Page 1 of 1"], app.buttons["editor-mode-view"], app.buttons["editor-mode-pen"], app.buttons["editor-mode-text"], app.buttons["editor-mode-select"], app.buttons["Stickers"], app.buttons["Insert"]]
        for control in controls {
            XCTAssertTrue(control.isHittable)
            XCTAssertTrue(interactionWindow(in: app).frame.contains(control.frame), "\(control.identifier) must fit fully on screen: \(control.frame)")
        }
        insertPage(in: app)
        insertPage(in: app)
        let canvas = app.scrollViews["note-canvas"]
        expectPage(3, of: 3, centeredIn: app)
        canvas.swipeRight()
        expectPage(2, of: 3, centeredIn: app)
        // Slow release is important: it takes the non-decelerating drag path.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)), withVelocity: 200, thenHoldForDuration: 0.15)
        expectPage(3, of: 3, centeredIn: app)
        canvas.swipeRight()
        expectPage(2, of: 3, centeredIn: app)
        canvas.swipeRight()
        expectPage(1, of: 3, centeredIn: app)
        canvas.swipeLeft()
        expectPage(2, of: 3, centeredIn: app)
    }

    func testPinchNeverTriggersUndoOrRedo() throws {
        let app = launch()
        typeText("Keep this during pinch", in: app)
        app.buttons["editor-mode-view"].tap()
        XCTAssertFalse(app.buttons["editor-redo"].isEnabled)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Keep this during pinch")
        let canvas = app.scrollViews["note-canvas"]
        let paper = app.images["page-surface-1"]
        let beforeWidth = paper.frame.width
        let beforeZoom = try nativeNoteZoom(in: app)
        capture("Paper before ordinary document pinch", app: app)
        // A small pinch near fit intentionally snaps back. Zoom beyond that
        // range once, then verify both native zoom and actual paper geometry.
        canvas.pinch(withScale: 4, velocity: 1)
        let zoomedWidth = paper.frame.width
        let zoomedIn = try nativeNoteZoom(in: app)
        capture("Actual paper after ordinary zoom-in contact", app: app)
        XCTAssertGreaterThan(zoomedIn, beforeZoom * 1.05, "Blank paper pinch must zoom the document")
        XCTAssertGreaterThan(zoomedWidth, beforeWidth * 1.05)
        XCTAssertEqual(zoomedWidth / beforeWidth, zoomedIn / beforeZoom, accuracy: 0.01)
        capture("Ordinary pinch enlarges the actual paper", app: app)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Keep this during pinch")
        XCTAssertFalse(app.buttons["editor-redo"].isEnabled)
        canvas.pinch(withScale: 0.5, velocity: -1)
        let zoomedOut = try nativeNoteZoom(in: app)
        capture("Actual paper after ordinary zoom-out contact", app: app)
        XCTAssertLessThan(zoomedOut, zoomedIn * 0.98, "Reverse pinch must reduce document zoom")
        XCTAssertLessThan(paper.frame.width, zoomedWidth * 0.98)
        XCTAssertEqual(paper.frame.width / zoomedWidth, zoomedOut / zoomedIn, accuracy: 0.01)
        capture("Reverse pinch reduces the actual paper", app: app)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Keep this during pinch")
        XCTAssertFalse(app.buttons["editor-redo"].isEnabled)
        app.buttons["editor-more"].tap()
        app.buttons["Fit Page"].tap()
        expectPage(1, of: 1, centeredIn: app)
        let ink = app.images["note-ink"].firstMatch
        XCTAssertTrue(ink.waitForExistence(timeout: 5))
        XCTAssertTrue(ink.isHittable, "History gestures must land on the rendered page ink surface")
        ink.tap(withNumberOfTaps: 1, numberOfTouches: 2)
        XCTAssertTrue(app.buttons["editor-redo"].isEnabled)
        XCTAssertTrue(ink.isHittable)
        ink.tap(withNumberOfTaps: 1, numberOfTouches: 3)
        XCTAssertEqual(app.textViews["note-text-editor"].value as? String, "Keep this during pinch")
        XCTAssertFalse(app.buttons["editor-redo"].isEnabled)
    }

    private func nativeNoteZoom(in app: XCUIApplication) throws -> Double {
        let metadata = app.descendants(matching: .any)["note-ink-metadata"].firstMatch
        XCTAssertTrue(metadata.waitForExistence(timeout: 5))
        let value = try XCTUnwrap(metadata.value as? String)
        let zoom = try JSONDecoder().decode(DrawingEvidence.self, from: Data(value.utf8)).zoom
        XCTAssertGreaterThan(zoom, 0)
        return zoom
    }

    func testStickerOnlyPageConversionAndConvertToggle() {
        let app = launch()
        app.buttons["Stickers"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("Fire")
        app.buttons["Fire"].tap()
        XCTAssertTrue(app.images["sticker-emoji-fire"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "sticker search must release the keyboard when the picker closes")
        app.buttons["editor-more"].tap()
        app.buttons["editor-handwriting"].tap()
        app.buttons["Convert Page to Text…"].tap()
        XCTAssertTrue(app.staticTexts["No Handwriting Found"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Use"].isEnabled)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.images["sticker-emoji-fire"].exists)
        app.buttons["editor-more"].tap()
        app.buttons["editor-handwriting"].tap()
        app.buttons["Convert Handwriting"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["editor-more"].tap()
        app.buttons["editor-handwriting"].tap()
        app.buttons["Convert Handwriting"].tap()
        let canvas = app.scrollViews["note-canvas"]
        let ink = app.images["note-ink"].firstMatch
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.55))
            .press(forDuration: 0.05, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)),
                   withVelocity: 150, thenHoldForDuration: 0.1)
        let drawn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1 strokes"), object: ink)
        XCTAssertEqual(XCTWaiter.wait(for: [drawn], timeout: 5), .completed)
        let lostInk = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "1 strokes"), object: ink)
        lostInk.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [lostInk], timeout: 5), .completed,
                       "Turning conversion off must retain the actual drawing")
        app.buttons["Done"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.images["sticker-emoji-fire"].exists)
        app.buttons["editor-more"].tap()
        app.buttons["Fit Page"].tap()
        XCTAssertFalse(app.buttons["Fit Page"].exists)
        expectPage(1, of: 1, centeredIn: app)
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testEndPullCreatesOnePageAndCentersIt() {
        let app = launch()
        let canvas = app.scrollViews["note-canvas"]
        let start = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let end = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 600, thenHoldForDuration: 0.8)
        expectPage(2, of: 2, centeredIn: app)
        app.buttons["editor-undo"].tap()
        expectPage(1, of: 1, centeredIn: app)
        app.buttons["editor-redo"].tap()
        expectPage(2, of: 2, centeredIn: app)
    }
    private func capture(_ name: String, app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTextCornersRewrapUndoAndPersist() {
        let app = launch()
        let content = "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty."
        typeText(content, in: app)
        app.buttons["editor-mode-select"].tap()
        let text = app.textViews["note-text-editor"]
        // The text view is read-only in Select; the tap belongs to its element container.
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let handle = app.otherElements["resize-handle-1"].firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = text.frame
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: -before.width * 0.4, dy: 0))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.1)
        XCTAssertLessThan(text.frame.width, before.width * 0.8)
        XCTAssertGreaterThan(text.frame.height, before.height, "a narrower text box must wrap into more lines")
        XCTAssertEqual(text.frame.minX, before.minX, accuracy: 2)
        XCTAssertEqual(text.value as? String, content)
        let resized = text.frame
        capture("Text wraps after corner resize", app: app)
        app.buttons["editor-undo"].tap()
        XCTAssertEqual(text.frame.width, before.width, accuracy: 2)
        app.buttons["editor-redo"].tap()
        XCTAssertEqual(text.frame.width, resized.width, accuracy: 2)
        app.buttons["editor-back"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, content)
        XCTAssertEqual(text.frame.width, resized.width, accuracy: 2)
    }

    func testArtCornerChangesSizeWithoutMovingOppositeCorner() {
        let app = launch()
        app.buttons["Stickers"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap(); search.typeText("Fire")
        app.buttons["Fire"].tap()
        let sticker = app.images["sticker-emoji-fire"]
        XCTAssertTrue(sticker.waitForExistence(timeout: 5))
        let before = sticker.frame
        let corner = sticker.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
        corner.press(forDuration: 0.05, thenDragTo: corner.withOffset(CGVector(dx: 45, dy: 40)), withVelocity: 150, thenHoldForDuration: 0.1)
        XCTAssertGreaterThan(sticker.frame.width, before.width + 20)
        XCTAssertGreaterThan(sticker.frame.height, before.height + 20)
        XCTAssertEqual(sticker.frame.minX, before.minX, accuracy: 2)
        XCTAssertEqual(sticker.frame.minY, before.minY, accuracy: 2)
        capture("Sticker resized using bottom right corner", app: app)
        app.buttons["editor-undo"].tap()
        XCTAssertEqual(sticker.frame.width, before.width, accuracy: 2)
    }

    func testAIQuestionClearsAndAnswerInheritsCurrentPaper() {
        let app = launch(arguments: ["-ai.backend", "remote", "-ai.baseURL", "http://127.0.0.1:18766/v1", "-ai.model", "fixture"])
        app.buttons["editor-more"].tap()
        app.buttons["Paper…"].tap()
        let cornell = app.buttons["Cornell Notes"].firstMatch
        XCTAssertTrue(cornell.waitForExistence(timeout: 5))
        cornell.tap()
        app.buttons["Apply"].tap()
        let original = app.images["page-surface-1"]
        let paper = original.value as? String
        XCTAssertEqual(paper, "Cornell Notes")
        app.buttons["editor-more"].tap()
        app.buttons["Transcripts and AI"].tap()
        app.buttons["AI"].tap()
        let question = app.descendants(matching: .any)["ai-question"].firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.tap(); question.typeText("Explain photosynthesis")
        app.buttons["Send"].tap()
        XCTAssertTrue(["", "Ask a question"].contains(question.value as? String ?? ""))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        let add = app.buttons["Add to Note"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        app.buttons["inspector-done"].tap()
        XCTAssertTrue(app.buttons["inspector-done"].waitForNonExistence(timeout: 5))
        expectPage(2, of: 2, centeredIn: app)
        XCTAssertEqual(app.images["page-surface-2"].value as? String, paper)
        let answer = app.textViews["note-text-editor"]
        XCTAssertEqual(answer.value as? String, "Fixture overview: Notes explain how plants convert sunlight into energy.")
        capture("AI answer on selected Cornell paper", app: app)
        app.buttons["editor-back"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch.tap()
        app.scrollViews["note-canvas"].swipeLeft()
        expectPage(2, of: 2, centeredIn: app)
        XCTAssertEqual(app.images["page-surface-2"].value as? String, paper)
        XCTAssertEqual(answer.value as? String, "Fixture overview: Notes explain how plants convert sunlight into energy.")
    }

    func testPageSwipesAfterRotationAndFit() {
        let app = launch()
        insertPage(in: app); insertPage(in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["editor-more"].tap(); app.buttons["Fit Page"].tap()
        let canvas = app.scrollViews["note-canvas"]
        for number in [2, 1] { canvas.swipeRight(); expectPage(number, of: 3, centeredIn: app) }
        for number in [2, 3] { canvas.swipeLeft(); expectPage(number, of: 3, centeredIn: app) }
        capture("Page center after landscape swipes", app: app)
    }

}
