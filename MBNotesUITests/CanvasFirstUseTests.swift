import XCTest

/// Runs before the other UI suites to exercise the first editor opened by a fresh app.
final class CanvasFirstUseTests: UIInteractionTestCase {
    func testFirstPaperTapCreatesOneTextBoxAndSavesItsContent() {
        let app = launch(extraArguments: ["-captureTextDoneEvents", "-captureLibraryCreation"])
        createQuickNote(in: app)
        XCTAssertTrue(app.buttons["editor-mode-view"].isSelected, "Notes should open ready to read and navigate on both device sizes")
        tap("editor-mode-text", in: app)
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "selected == true"), object: app.buttons["editor-mode-text"])
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed,
                       "The first Text tap must activate typing mode without a retry")
        let canvas = app.scrollViews["note-canvas"]
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        let point = canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4))
        XCTAssertTrue(paper.frame.contains(point.screenPoint), "The first touch must be on actual paper")
        XCTAssertEqual(app.textViews.matching(identifier: "note-text-editor").count, 0)
        point.tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5), "One paper tap must create the editor without a retry")
        XCTAssertEqual(app.textViews.matching(identifier: "note-text-editor").count, 1)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        completeKeyboardIntroduction(in: app, from: text)
        let content = "Saved from the first paper tap"
        text.typeText(content)
        capture("First paper tap opens the actual text editor and keyboard", in: app)
        finishTyping(in: app)
        tap("editor-back", in: app)
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 10), "Back must remove the first-use editor")
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, content)
        capture("First-use text survives reopening", in: app)
    }

    func testFirstUseThreeTypingAndDoneCyclesSaveAllBoxesThroughRestart() {
        let diagnosticArguments = ["-captureTextDoneEvents"]
        let app = launch(extraArguments: diagnosticArguments)
        createQuickNote(in: app)
        let contents = ["First cycle saved text", "Second cycle saved text", "Third cycle saved text"]
        let canvas = app.scrollViews["note-canvas"]
        let paper = app.images["page-surface-1"]
        let boxes = app.textViews.matching(identifier: "note-text-editor")

        for (index, content) in contents.enumerated() {
            XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
            XCTAssertEqual(boxes.count, index)
            tap("editor-mode-text", in: app)
            let selected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "selected == true"), object: app.buttons["editor-mode-text"])
            XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
            XCTAssertTrue(paper.waitForExistence(timeout: 5))
            let point = paper.coordinate(withNormalizedOffset: CGVector(
                dx: 0.25, dy: 0.25 + Double(index) * 0.2))
            XCTAssertTrue(paper.frame.contains(point.screenPoint))
            XCTAssertTrue(canvas.frame.intersection(interactionWindow(in: app).frame).contains(point.screenPoint),
                          "Each new text box must begin on visible paper")
            point.tap()
            let created = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                boxes.count == index + 1
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [created], timeout: 5), .completed,
                           "One paper contact must create exactly one additional text box")
            // Prior cycles already have distinct nonempty exact content.
            // Resolve the sole new empty box rather than relying on AX order.
            let emptyBoxes = boxes.matching(NSPredicate(format: "value == %@ OR value == NIL", ""))
            XCTAssertEqual(emptyBoxes.count, 1)
            let text = emptyBoxes.firstMatch
            XCTAssertTrue(text.waitForExistence(timeout: 5))
            completeKeyboardIntroduction(in: app, from: text)
            text.typeText(content)
            let typed = boxes.matching(NSPredicate(format: "value == %@", content)).firstMatch
            XCTAssertTrue(typed.waitForExistence(timeout: 5))
            XCTAssertEqual(typed.value as? String, content)
            capture("Typing cycle \(index + 1) before its single Done contact", in: app)
            // The shared helper performs one native Done tap and checks all
            // keyboard owners plus removal of the actual formatting strip.
            finishTyping(in: app)
            XCTAssertTrue(app.buttons["editor-mode-view"].isSelected)
            XCTAssertEqual(boxes.count, index + 1)
            XCTAssertEqual(boxes.allElementsBoundByIndex.compactMap { $0.value as? String }.sorted(),
                           Array(contents.prefix(index + 1)).sorted())
            capture("Typing cycle \(index + 1) content after Done", in: app)
        }

        tap("editor-back", in: app)
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 10))
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Note ")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        let tileIdentifier = tile.identifier
        tile.tap()
        verifyThreeCycleContent(contents, in: app)
        capture("Three Done cycles survive closing and reopening the actual note", in: app)

        app.terminate()
        let restarted = launch(keepLibrary: true, extraArguments: diagnosticArguments)
        tap(tileIdentifier, in: restarted)
        verifyThreeCycleContent(contents, in: restarted)
        capture("Three Done cycles retain exact content after process restart", in: restarted)
    }

    private func verifyThreeCycleContent(_ contents: [String], in app: XCUIApplication) {
        let canvas = app.scrollViews["note-canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        let boxes = app.textViews.matching(identifier: "note-text-editor")
        XCTAssertEqual(boxes.count, contents.count)
        XCTAssertEqual(boxes.allElementsBoundByIndex.compactMap { $0.value as? String }.sorted(), contents.sorted())
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        XCTAssertFalse(app.buttons["text-format-done"].exists)
        for text in boxes.allElementsBoundByIndex {
            let visible = text.frame.intersection(canvas.frame).intersection(interactionWindow(in: app).frame)
            XCTAssertFalse(visible.isNull)
            XCTAssertGreaterThan(visible.width, 1)
            XCTAssertGreaterThan(visible.height, 1)
        }
    }
}
