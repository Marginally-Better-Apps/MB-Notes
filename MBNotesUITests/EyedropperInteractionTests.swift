import PencilKit
import XCTest
import UIKit

final class EyedropperInteractionTests: CanvasSelectionInteractionCase {
    func testVisiblePhotoSamplingCancelDragAndAppliedStrokePersistAfterRestart() throws {
        try exercisePhotoSampling(board: false)
    }

    func testVisibleWhiteboardPhotoSamplingCancelDragAndAppliedStrokePersistAfterRestart() throws {
        try exercisePhotoSampling(board: true)
    }

    private func exercisePhotoSampling(board: Bool) throws {
        let app = launch(extraArguments: ["-uiTestingImageFixture", "-uiTestingResetWritingTools"])
        tap("note-tile-Image editing fixture", in: app)
        if board { try copyFixturePhotoToWhiteboard(in: app) }
        let prefix = board ? "whiteboard-" : "editor-"
        configure("ballpoint", color: "#4C3AD6", width: 4, in: app, board: board)
        let photo = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        writingMenu("eyedropper", in: app, board: board)
        checkControls(["canvas-eyedropper-cancel", "canvas-eyedropper-use"], in: app)
        XCTAssertFalse(app.buttons["canvas-eyedropper-use"].isEnabled)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75)).tap()
        expectSample("#0000FF", in: app)
        tap("canvas-eyedropper-cancel", in: app)
        XCTAssertTrue(app.buttons["canvas-eyedropper-cancel"].waitForNonExistence(timeout: 5))
        openTools(in: app, board: board)
        let colorField = app.textFields["writing-color-hex"]
        reveal(colorField, in: app)
        XCTAssertEqual(colorField.value as? String, "#4C3AD6", "Cancel must preserve the previous real tool color")
        tap("writing-tools-done", in: app)

        configure("eraser", in: app, board: board)
        writingMenu("eyedropper", in: app, board: board)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.25)).tap()
        expectSample("#00FF00", in: app)
        let start = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.25))
        let end = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.75))
        start.press(forDuration: 0.05, thenDragTo: end)
        expectSample("#FFFF00", in: app)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
        expectSample("#FF0000", in: app)
        capture("Eyedropper samples actual photo pixels with a magnifier", in: app)
        tap("canvas-eyedropper-use", in: app)
        XCTAssertTrue(app.buttons["canvas-eyedropper-use"].waitForNonExistence(timeout: 5))
        openTools(in: app, board: board)
        XCTAssertEqual(app.buttons["writing-tool-ballpoint"].value as? String, "Selected",
                       "Use Color must return from the eraser to an actual writing tool")
        reveal(colorField, in: app)
        XCTAssertEqual(colorField.value as? String, "#FF0000")
        tap("writing-tools-done", in: app)
        try drawPath([CGPoint(x: 0.25, y: 0.65), CGPoint(x: 0.65, y: 0.65)], in: app, board: board, duration: 0.6)
        let drawn = try expectDrawing(in: app, board: board) { $0.count == 1 && $0.strokes.first?.color == "#FF0000" }
        XCTAssertEqual(drawn.strokes[0].type, PKInk.InkType.monoline.rawValue)
        XCTAssertGreaterThan(drawn.strokes[0].bounds.width, 30)
        capture("Actual ink uses the sampled red color", in: app)
        tap(prefix + "back", in: app); app.terminate()
        let reopened: XCUIApplication
        if board {
            reopened = canvasApp(board: true, keepLibrary: true)
        } else {
            reopened = launch(keepLibrary: true)
            tap("note-tile-Image editing fixture", in: reopened)
            XCTAssertTrue(reopened.scrollViews["note-canvas"].waitForExistence(timeout: 10))
        }
        let saved = try expectDrawing(in: reopened, board: board) { $0.count == 1 && $0.strokes.first?.color == "#FF0000" }
        try expectSamePath(saved.strokes[0], drawn.strokes[0])
        let savedPhoto = reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(savedPhoto.waitForExistence(timeout: 5))
        capture("Saved sampled-color ink and original photo after restart", in: reopened)
        writingMenu("eyedropper", in: reopened, board: board)
        savedPhoto.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75)).tap()
        expectSample("#0000FF", in: reopened)
        tap("canvas-eyedropper-cancel", in: reopened)
        XCTAssertTrue(reopened.buttons["canvas-eyedropper-cancel"].waitForNonExistence(timeout: 5))
    }

    private func copyFixturePhotoToWhiteboard(in app: XCUIApplication) throws {
        let photo = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        let target = photo.frame
        let visible = app.images["page-surface-1"].frame.intersection(interactionWindow(in: app).frame).insetBy(dx: 2, dy: 2)
        XCTAssertTrue(visible.contains(target), "Select the actual fully visible four-color fixture photo")
        selectionMenu("lasso-rectangle", in: app)
        XCTAssertTrue(app.images["canvas-mixed-selection"].waitForExistence(timeout: 5))
        let start = CGPoint(x: max(visible.minX, target.minX - 10), y: max(visible.minY, target.minY - 10))
        let end = CGPoint(x: min(visible.maxX, target.maxX + 10), y: min(visible.maxY, target.maxY + 10))
        try NativeDrawingGesture.draw(points: [start, end], duration: 0.6)
        expectSelection(strokes: 0, objects: 1, in: app)
        selectionMenu("selection-copy", in: app)
        tap("editor-back", in: app)
        XCTAssertTrue(app.scrollViews["note-canvas"].waitForNonExistence(timeout: 5))
        tap("library-add-button", in: app); tap("create-whiteboard", in: app)
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        selectionMenu("selection-paste", in: app, board: true)
        expectSelection(strokes: 0, objects: 1, in: app)
        let pasted = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "image-")).firstMatch
        XCTAssertTrue(pasted.waitForExistence(timeout: 5))
        XCTAssertTrue(interactionWindow(in: app).frame.contains(pasted.frame), "Public paste must render the image on the visible whiteboard")
        tap("whiteboard-mode-finish-tool", in: app)
        XCTAssertTrue(app.images["canvas-mixed-selection"].waitForNonExistence(timeout: 5))
    }

    private func expectSample(_ hex: String, in app: XCUIApplication) {
        let color = app.staticTexts["canvas-eyedropper-color"]
        XCTAssertTrue(color.waitForExistence(timeout: 5))
        let sampled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", hex), object: color)
        XCTAssertEqual(XCTWaiter.wait(for: [sampled], timeout: 5), .completed,
                       "The selected value must come from the actual rendered fixture pixel")
        XCTAssertTrue(app.buttons["canvas-eyedropper-use"].isEnabled)
    }
}
