import XCTest

final class EditorDismissalTests: UIInteractionTestCase {
    func testInteractiveDismissalSavesActiveTypingThroughRestart() {
        let app = launch()
        createQuickNote(in: app)
        for identifier in ["editor-more", "editor-title-menu"] {
            let control = app.buttons[identifier]
            XCTAssertTrue(control.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        // Reopen from the saved library tile before testing gesture dismissal.
        tap("editor-more", in: app)
        app.buttons["Rename…"].tap()
        let rename = app.alerts["Rename"]
        replaceText(in: rename.textFields.firstMatch, with: "Dismissal verification")
        rename.buttons["Rename"].tap()
        tap("editor-back", in: app)
        let tile = app.buttons["note-tile-Dismissal verification"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForExistence(timeout: 10))
        tap("editor-mode-text", in: app)
        let canvas = app.scrollViews["note-canvas"]
        let paper = app.images["page-surface-1"]
        XCTAssertTrue(paper.waitForExistence(timeout: 5))
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        checkControls(["editor-back", "editor-undo", "editor-redo", "editor-more"], in: app)
        guard let (start, end) = dismissalCoordinates(in: app, prefix: "editor", canvas: canvas) else { return }
        capture("Active text editor before downward dismissal", in: app)
        let content = "Fresh zoom dismissal text"
        text.typeText(content)
        // No Done, Back, screenshot or wait between the fresh edit and the drag.
        start.press(forDuration: 0.01, thenDragTo: end,
                    withVelocity: 800, thenHoldForDuration: 0)
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 10),
                      "The actual downward gesture must remove the editor; there is no Back fallback")
        XCTAssertTrue(app.buttons["new-note-button"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        capture("Library after interactive editor dismissal", in: app)
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10),
                      "The saved tile must mount a fresh editor after gesture dismissal")
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, content)
        XCTAssertFalse(app.keyboards.firstMatch.exists,
                       "Reopening must display saved text without restoring its old keyboard")
        capture("Fresh text reopened after gesture dismissal", in: app)
        // The first reopen verifies the dismissal save. Relaunch verifies disk durability.
        app.terminate()
        app.launchArguments.append("-uiTestingKeepLibrary")
        app.launch()
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, content)
        let visible = text.frame.intersection(canvas.frame).intersection(interactionWindow(in: app).frame)
        XCTAssertFalse(visible.isNull)
        XCTAssertGreaterThan(visible.width, 1)
        XCTAssertGreaterThan(visible.height, 1)
        capture("Dismissed editor content survives process restart", in: app)
    }

    func testWhiteboardDismissalSavesActiveTypingThroughRestart() {
        let app = launch()
        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        let canvas = app.scrollViews["whiteboard-canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        tap("whiteboard-more", in: app)
        app.buttons["Rename"].tap()
        let rename = app.alerts["Rename Whiteboard"]
        replaceText(in: rename.textFields.firstMatch, with: "Whiteboard dismissal verification")
        rename.buttons["Rename"].tap()
        tap("whiteboard-back", in: app)
        let tile = app.buttons["note-tile-Whiteboard dismissal verification"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["whiteboard-mode-view"].isSelected)
        tap("whiteboard-mode-text", in: app)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3)).tap()
        let text = app.textViews["note-text-editor"].firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        guard let (start, end) = dismissalCoordinates(in: app, prefix: "whiteboard", canvas: canvas) else { return }
        capture("Active whiteboard text before downward dismissal", in: app)
        let content = "Fresh whiteboard dismissal text"
        text.typeText(content)
        start.press(forDuration: 0.01, thenDragTo: end,
                    withVelocity: 800, thenHoldForDuration: 0)
        XCTAssertTrue(canvas.waitForNonExistence(timeout: 10), "The downward gesture must remove the whiteboard")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        XCTAssertTrue(tile.isHittable)
        tile.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, content)
        XCTAssertEqual(app.textViews.matching(identifier: "note-text-editor").count, 1)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.terminate()
        app.launchArguments.append("-uiTestingKeepLibrary")
        app.launch()
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        XCTAssertEqual(text.value as? String, content)
        let visible = text.frame.intersection(canvas.frame).intersection(interactionWindow(in: app).frame)
        XCTAssertFalse(visible.isNull)
        XCTAssertGreaterThan(visible.height, 1)
        XCTAssertGreaterThan(visible.width, 1)
        capture("Whiteboard text survives dismissal and process restart", in: app)
    }

    private func dismissalCoordinates(in app: XCUIApplication, prefix: String, canvas: XCUIElement)
        -> (XCUICoordinate, XCUICoordinate)? {
        let back = app.buttons[prefix + "-back"]
        XCTAssertTrue(back.exists)
        let frame = interactionWindow(in: app).frame
        let headerFrame = CGRect(x: frame.minX, y: back.frame.minY, width: frame.width, height: back.frame.height)
        let controls = app.buttons.allElementsBoundByIndex
        var candidates: [(CGRect, [CGRect])] = []
        // Empty tool-strip space is below iPad's draggable window title bar and
        // outside the document's scrolling and text-input gesture recognizers.
        for identifier in [prefix + "-mode-view", prefix == "editor" ? "editor-pages" : "whiteboard-origin"] {
            let rowY = app.buttons[identifier].frame.midY
            guard rowY > headerFrame.maxY, rowY < canvas.frame.minY else { continue }
            let rowControls = controls.compactMap { control -> CGRect? in
                let bounds = control.frame
                guard bounds.minY <= rowY, bounds.maxY >= rowY,
                      bounds.intersects(frame), control.isHittable else { return nil }
                return bounds
            }.sorted { $0.minX < $1.minX }
            var left = frame.minX + 12
            for control in rowControls {
                if control.minX > left {
                    candidates.append((CGRect(x: left, y: rowY, width: control.minX - left, height: 1), rowControls))
                }
                left = max(left, control.maxX)
            }
            if left < frame.maxX - 12 {
                candidates.append((CGRect(x: left, y: rowY, width: frame.maxX - 12 - left, height: 1), rowControls))
            }
        }
        guard let (gap, rowControls) = candidates.max(by: { $0.0.width < $1.0.width }), gap.width >= 8 else {
            XCTFail("The tool strip needs an unoccupied area for the dismissal gesture")
            return nil
        }
        let startPoint = CGPoint(x: gap.midX, y: gap.minY)
        XCTAssertTrue(frame.contains(startPoint))
        XCTAssertFalse(canvas.frame.contains(startPoint))
        XCTAssertFalse(headerFrame.contains(startPoint))
        XCTAssertFalse(rowControls.contains { $0.contains(startPoint) })
        let origin = interactionWindow(in: app).coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: startPoint.x - frame.minX,
                                               dy: startPoint.y - frame.minY))
        let end = start.withOffset(CGVector(dx: 0, dy: frame.height * 0.45))
        return (start, end)
    }

}
