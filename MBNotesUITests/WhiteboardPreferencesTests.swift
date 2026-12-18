import XCTest

final class WhiteboardPreferencesTests: UIInteractionTestCase {
    private func draw(in app: XCUIApplication, y: CGFloat = 0.35) {
        let canvas = app.scrollViews["whiteboard-canvas"]
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: y))
            .press(forDuration: 0.05,
                   thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: y + 0.05)),
                   withVelocity: 150, thenHoldForDuration: 0.1)
    }

    private func fingerDrawing(_ enabled: Bool, in app: XCUIApplication, change: Bool = false) {
        let back = app.buttons["whiteboard-back"]
        XCTAssertTrue(back.waitForExistence(timeout: 5))
        let window = interactionWindow(in: app)
        XCTAssertTrue(window.frame.contains(back.frame))
        let inertMargin = window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: 4, dy: back.frame.midY - window.frame.minY))
        tap("whiteboard-more", in: app)
        let toggle = app.buttons["Draw with Finger"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertTrue(toggle.isHittable)
        XCTAssertEqual(toggle.isSelected, enabled, "The native menu checkmark must show the live preference")
        if change { toggle.tap() }
        else { inertMargin.tap() }
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5), "The preference menu must dismiss before drawing")
    }

    private func reopenBoard(in app: XCUIApplication) {
        let board = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "note-tile-Whiteboard ")).firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10))
        XCTAssertTrue(board.isHittable)
        board.tap()
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
    }

    func testFingerDrawingPreferenceControlsRealInkAndSurvivesReopenAndRestart() {
        let app = launch(extraArguments: ["-uiTestingBlockWhiteboardHistory"])
        tap("library-add-button", in: app)
        tap("create-whiteboard", in: app)
        tap("whiteboard-mode-pen", in: app)
        let ink = app.images["whiteboard-ink"]
        XCTAssertTrue(ink.waitForExistence(timeout: 5))
        draw(in: app)
        expectInkCount(1, element: ink)
        tap("whiteboard-undo", in: app)
        expectInkCount(0, element: ink)
        tap("whiteboard-redo", in: app)
        expectInkCount(1, element: ink)
        // Launch arguments establish the initial state. Change the actual native toggle.
        fingerDrawing(true, in: app, change: true)
        fingerDrawing(false, in: app)
        draw(in: app, y: 0.5)
        expectInkCount(1, element: ink)
        XCTAssertTrue(app.buttons["whiteboard-mode-pen"].isSelected)
        capture("Finger drawing disabled preserves the existing stroke", in: app)
        tap("whiteboard-back", in: app)
        app.terminate()
        // NSArgumentDomain overrides stored defaults. Remove both flag and value
        // so the next process must load the preference written by the menu action.
        guard let flag = app.launchArguments.firstIndex(of: "-fingerDrawing"),
              flag + 1 < app.launchArguments.count else {
            XCTFail("The initial preference seed must be removable")
            return
        }
        app.launchArguments.removeSubrange(flag...(flag + 1))
        app.launchArguments.append("-uiTestingKeepLibrary")
        app.launch()
        reopenBoard(in: app)
        expectInkCount(1, element: ink)
        fingerDrawing(false, in: app, change: true)
        fingerDrawing(true, in: app)
        tap("whiteboard-mode-pen", in: app)
        draw(in: app, y: 0.5)
        expectInkCount(2, element: ink)
        tap("whiteboard-undo", in: app)
        expectInkCount(1, element: ink)
        tap("whiteboard-redo", in: app)
        expectInkCount(2, element: ink)
        capture("Restored preference enables a second actual stroke", in: app)
        tap("whiteboard-back", in: app)
        reopenBoard(in: app)
        expectInkCount(2, element: ink)
        fingerDrawing(true, in: app)
        tap("whiteboard-back", in: app)
        app.terminate()
        app.launch()
        reopenBoard(in: app)
        expectInkCount(2, element: ink)
        fingerDrawing(true, in: app)
        capture("Saved whiteboard ink and finger preference after restart", in: app)
    }
}
