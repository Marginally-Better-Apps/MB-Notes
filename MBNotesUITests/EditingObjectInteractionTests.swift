import XCTest
import UIKit

/// Exercise real object actions and reopen the saved document, not a model-only fixture.
final class EditingObjectInteractionTests: UIInteractionTestCase {
    func testLineArrowAndRectanglePickerTypesRenderAndPersist() {
        exerciseShapeTypes(["Line", "Arrow", "Rectangle"])
    }

    func testEllipseAndTrianglePickerTypesRenderAndPersist() {
        exerciseShapeTypes(["Ellipse", "Triangle"])
    }

    func testDiamondAndStarPickerTypesRenderAndPersist() {
        exerciseShapeTypes(["Diamond", "Star"])
    }

    func testNativeShapeColorPickersRenderDifferentBorderFillAndLabelAfterRestart() throws {
        let app = launch()
        createQuickNote(in: app); rename("Native shape colors acceptance", in: app)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        let label = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(label, in: app); label.tap(); label.typeText("BLUE LABEL")
        tap("shape-picker-add", in: app)
        let shape = shapeOfType("Rectangle", in: app)
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
        shape.tap(); openSelectedObject(in: app); tap("editor-shape-style", in: app)
        guard nativeShapeColor("shape-border-color", set: "FF0000", in: app) else { return }
        setShapeFill(true, in: app)
        guard nativeShapeColor("shape-fill-color", set: "00FF00", in: app),
              nativeShapeColor("shape-label-color", set: "0000FF", in: app) else { return }
        tap("shape-style-done", in: app); tap("editor-mode-view", in: app)
        try assertRenderedShapeColors(shape, in: app)
        capture("Native picker colors produce actual red border green fill and blue label", in: app)
        tap("editor-back", in: app); app.terminate()

        let reopened = launch(keepLibrary: true)
        tap("note-tile-Native shape colors acceptance", in: reopened)
        let saved = shapeOfType("Rectangle", in: reopened)
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "BLUE LABEL")
        try assertRenderedShapeColors(saved, in: reopened)
        capture("Saved native shape colors render after restart", in: reopened)
        tap("editor-mode-select", in: reopened)
        saved.tap(); openSelectedObject(in: reopened); tap("editor-shape-style", in: reopened)
        guard nativeShapeColor("shape-border-color", expect: "FF0000", in: reopened),
              nativeShapeColor("shape-fill-color", expect: "00FF00", in: reopened),
              nativeShapeColor("shape-label-color", expect: "0000FF", in: reopened) else { return }
        tap("shape-style-cancel", in: reopened)
    }

    func testShapeFillBorderPatternAndLabelSizeSaveWhileCancelDiscardsDraft() {
        let app = launch()
        createQuickNote(in: app)
        rename("Saved shape style acceptance", in: app)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        let label = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(label, in: app); label.tap(); label.typeText("Styled rectangle")
        tap("shape-picker-add", in: app)
        let shape = shapeOfType("Rectangle", in: app)
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
        shape.tap(); openSelectedObject(in: app); tap("editor-shape-style", in: app)
        incrementShapeStepper("shape-border-width", times: 3, in: app)
        chooseShapePattern("Dashed", in: app)
        setShapeFill(true, in: app)
        incrementShapeStepper("shape-label-size", times: 3, in: app)
        assertShapeStepper("shape-label-size", title: "Size", equals: 20, in: app)
        tap("shape-style-done", in: app)
        XCTAssertEqual(shape.value as? String, "Styled rectangle")
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Edit Shape")
        capture("Applied filled dashed rectangle with thicker border and larger label", in: app)

        shape.tap(); openSelectedObject(in: app); tap("editor-shape-style", in: app)
        assertShapeStyle(width: 3.5, pattern: "Dashed", fill: true, labelSize: 20, in: app)
        tap("shape-style-cancel", in: app)
        tap("editor-undo", in: app)
        shape.tap(); openSelectedObject(in: app); tap("editor-shape-style", in: app)
        assertShapeStyle(width: 2, pattern: "Solid", fill: false, labelSize: 17, in: app)
        tap("shape-style-cancel", in: app)
        tap("editor-redo", in: app)
        shape.tap(); openSelectedObject(in: app); tap("editor-shape-style", in: app)
        incrementShapeStepper("shape-border-width", times: 1, in: app)
        chooseShapePattern("Dotted", in: app)
        setShapeFill(false, in: app)
        incrementShapeStepper("shape-label-size", times: 1, in: app)
        tap("shape-style-cancel", in: app)
        capture("Cancelling a shape style draft leaves the applied fill and dash visible", in: app)
        tap("editor-back", in: app); app.terminate()

        let reopened = launch(keepLibrary: true)
        tap("note-tile-Saved shape style acceptance", in: reopened)
        let saved = shapeOfType("Rectangle", in: reopened)
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertEqual(saved.value as? String, "Styled rectangle")
        capture("Saved styled rectangle after restart", in: reopened)
        tap("editor-mode-select", in: reopened)
        saved.tap(); openSelectedObject(in: reopened); tap("editor-shape-style", in: reopened)
        assertShapeStyle(width: 3.5, pattern: "Dashed", fill: true, labelSize: 20, in: reopened)
        let savedLabel = reopened.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        XCTAssertEqual(savedLabel.value as? String, "Styled rectangle")
        capture("Reopened style form reads actual persisted fill border pattern and label size", in: reopened)
        tap("shape-style-cancel", in: reopened)
    }

    func testInsertedShapeStyleGeometryAndLockSurviveReopening() {
        let app = launch()
        createQuickNote(in: app)
        rename("Shape editing acceptance", in: app)
        tap("editor-insert", in: app)
        tap("editor-insert-shape", in: app)
        let label = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(label, in: app)
        label.tap(); label.typeText("Flow step")
        tap("shape-picker-add", in: app)
        XCTAssertTrue(label.waitForNonExistence(timeout: 5))
        let shape = firstObject("shape-", in: app)
        XCTAssertTrue(shape.waitForExistence(timeout: 5))
        XCTAssertEqual(shape.value as? String, "Flow step")
        shape.tap()
        openSelectedObject(in: app)
        tap("editor-shape-style", in: app)
        let styleLabel = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(styleLabel, in: app)
        styleLabel.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        // Keyboard presentation moves the Form; place the caret at the real
        // field's trailing edge before deleting its existing label.
        bringIntoView(styleLabel, in: app)
        styleLabel.coordinate(withNormalizedOffset: CGVector(dx: 0.99, dy: 0.5)).tap()
        let previousLabel = styleLabel.value as? String ?? ""
        styleLabel.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: previousLabel.count))
        let emptiedLabel = styleLabel.value as? String ?? ""
        XCTAssertTrue(emptiedLabel.isEmpty || emptiedLabel == styleLabel.placeholderValue)
        styleLabel.typeText("Reviewed step")
        XCTAssertEqual(styleLabel.value as? String, "Reviewed step")
        tap("shape-style-done", in: app)
        expectValue("Reviewed step", on: shape)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Edit Shape")
        let initialSize = shape.frame.size
        shape.pinch(withScale: 1.2, velocity: 1)
        XCTAssertGreaterThan(shape.frame.width, initialSize.width * 1.05)
        shape.rotate(.pi / 8, withVelocity: 1)
        capture("Shape resizing and rotation use the actual object", in: app)
        let beforeMove = pagePosition(of: shape, in: app)
        shape.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: shape.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.65)))
        let afterMove = pagePosition(of: shape, in: app)
        XCTAssertGreaterThan(hypot(afterMove.x - beforeMove.x, afterMove.y - beforeMove.y), 0.015)
        shape.tap()
        openSelectedObject(in: app)
        tap("editor-selection-lock", in: app)
        expectValue("Reviewed step, Locked", on: shape)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Lock Object")
        let lockedPosition = pagePosition(of: shape, in: app)
        shape.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: shape.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)))
        let afterLockedDrag = pagePosition(of: shape, in: app)
        XCTAssertEqual(afterLockedDrag.x, lockedPosition.x, accuracy: 0.01)
        XCTAssertEqual(afterLockedDrag.y, lockedPosition.y, accuracy: 0.01)
        openSelectedObject(in: app)
        let delete = app.buttons["editor-selection-delete"]
        XCTAssertTrue(delete.exists)
        XCTAssertFalse(delete.isEnabled)
        dismissMenu(in: app)
        capture("Shape label, moved geometry and locked state", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Shape editing acceptance", in: reopened)
        let savedShape = firstObject("shape-", in: reopened)
        XCTAssertTrue(savedShape.waitForExistence(timeout: 5))
        XCTAssertEqual(savedShape.value as? String, "Reviewed step, Locked")
        let savedPosition = pagePosition(of: savedShape, in: reopened)
        XCTAssertEqual(savedPosition.x, lockedPosition.x, accuracy: 0.01)
        XCTAssertEqual(savedPosition.y, lockedPosition.y, accuracy: 0.01)
        tap("editor-mode-select", in: reopened)
        savedShape.tap()
        openSelectedObject(in: reopened)
        tap("editor-selection-unlock", in: reopened)
        expectValue("Reviewed step", on: savedShape)
        tap("editor-undo", in: reopened)
        expectValue("Reviewed step, Locked", on: savedShape)
        capture("Saved shape unlock is reversible", in: reopened)
    }

    func testTapeInsertionCancelAndNativeColorRenderAfterRestart() throws {
        let app = launch()
        createQuickNote(in: app); rename("Native tape color acceptance", in: app)
        tap("editor-insert", in: app); tap("editor-insert-tape", in: app)
        guard NativeColorPickerInteraction.choose("tape-color-picker", set: "FF0000",
                formTitle: "Study Tape", formAction: "tape-picker-add", in: app,
                reveal: { self.bringIntoView($0, in: app) }) else { return }
        tap("tape-picker-cancel", in: app)
        XCTAssertTrue(app.buttons["tape-picker-add"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).count, 0,
                       "Cancel must discard the colored tape draft without inserting a cover")
        tap("editor-insert", in: app); tap("editor-insert-tape", in: app)
        guard NativeColorPickerInteraction.choose("tape-color-picker", set: "0000FF",
                formTitle: "Study Tape", formAction: "tape-picker-add", in: app,
                reveal: { self.bringIntoView($0, in: app) }) else { return }
        tap("tape-picker-add", in: app); tap("editor-mode-view", in: app)
        let tape = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(tape.waitForExistence(timeout: 5)); XCTAssertEqual(tape.value as? String, "Covered")
        try assertBlueCover(tape, in: app)
        capture("Canceled red draft inserts nothing; native picker inserts actual blue tape", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Native tape color acceptance", in: reopened)
        let saved = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5)); XCTAssertEqual(saved.value as? String, "Covered")
        try assertBlueCover(saved, in: reopened)
        capture("The actual native tape color renders after saved reopening", in: reopened)
        saved.tap(); expectValue("Revealed", on: saved)
        tap("editor-undo", in: reopened); expectValue("Covered", on: saved)
        try assertBlueCover(saved, in: reopened)
    }

    private func assertBlueCover(_ tape: XCUIElement, in app: XCUIApplication) throws {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let window = interactionWindow(in: app).frame
        let frame = tape.frame.insetBy(dx: 3, dy: 3)
        let pixels = CGRect(x: (frame.minX - window.minX) * CGFloat(image.width) / window.width,
                            y: (frame.minY - window.minY) * CGFloat(image.height) / window.height,
                            width: frame.width * CGFloat(image.width) / window.width,
                            height: frame.height * CGFloat(image.height) / window.height).integral
        let crop = try XCTUnwrap(image.cropping(to: pixels))
        var bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try XCTUnwrap(CGContext(data: storage.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(crop.width), height: CGFloat(crop.height)))
        }
        let blue = stride(from: 0, to: bytes.count, by: 4).filter {
            bytes[$0] < 80 && bytes[$0 + 1] < 80 && bytes[$0 + 2] > 180
        }.count
        XCTAssertGreaterThan(Double(blue) / Double(max(1, crop.width * crop.height)), 0.85,
                             "The covered tape's actual rendered interior must use its selected blue")
    }

    func testStudyTapeRevealUndoAndSavedCoverState() {
        let app = launch()
        createQuickNote(in: app)
        rename("Tape editing acceptance", in: app)
        enterText("Answer remains saved under tape", in: app)
        tap("editor-insert", in: app)
        tap("editor-insert-tape", in: app)
        tap("tape-picker-add", in: app)
        let tape = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(tape.waitForExistence(timeout: 5))
        XCTAssertEqual(tape.value as? String, "Covered")
        tap("editor-mode-view", in: app)
        tape.tap()
        expectValue("Revealed", on: tape)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Reveal Tape")
        XCTAssertEqual(app.textViews["note-text-editor"].firstMatch.value as? String, "Answer remains saved under tape")
        tap("editor-undo", in: app)
        expectValue("Covered", on: tape)
        tap("editor-redo", in: app)
        expectValue("Revealed", on: tape)
        tape.tap()
        expectValue("Covered", on: tape)
        capture("Study tape cover and saved underlying answer", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Tape editing acceptance", in: reopened)
        let savedTape = reopened.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "tape-")).firstMatch
        XCTAssertTrue(savedTape.waitForExistence(timeout: 5))
        XCTAssertEqual(savedTape.value as? String, "Covered")
        savedTape.tap()
        expectValue("Revealed", on: savedTape)
        XCTAssertEqual(reopened.textViews["note-text-editor"].firstMatch.value as? String, "Answer remains saved under tape")
        capture("Reopened tape reveals the original saved answer", in: reopened)
    }

    func testImageCropCancelApplyResetAndLockSurviveReopening() {
        let app = launch(extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: app)
        tap("editor-mode-select", in: app)
        let photo = firstObject("image-", in: app)
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap()
        openSelectedObject(in: app)
        tap("editor-image-crop", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        let landscape = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = interactionWindow(in: app).frame
            return frame.width > frame.height
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [landscape], timeout: 5), .completed)
        let preview = app.descendants(matching: .any).matching(identifier: "image-crop-preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        let right = app.sliders["image-crop-right"]
        let requiredScroll = !right.isHittable
        XCTAssertTrue(preview.isHittable)
        preview.swipeUp()
        if requiredScroll {
            let scrolled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: right)
            XCTAssertEqual(XCTWaiter.wait(for: [scrolled], timeout: 5), .completed,
                           "Rectangle crop must let a vertical swipe over the actual image reach Keep Area controls")
        }
        XCTAssertTrue(right.isHittable)
        capture("Rectangle crop controls stay reachable after scrolling over the image", in: app)
        let originalRight = right.value as? String
        right.adjust(toNormalizedSliderPosition: 0.45)
        let cancelledRight = Double(right.value as? String ?? "") ?? .nan
        XCTAssertGreaterThan(cancelledRight, 0.25)
        XCTAssertLessThan(cancelledRight, 0.5, "The actual draft must remove the original image's right half")
        tap("image-crop-cancel", in: app)
        XCUIDevice.shared.orientation = .portrait
        let portrait = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = interactionWindow(in: app).frame
            return frame.height > frame.width
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [portrait], timeout: 5), .completed)
        XCTAssertFalse((photo.value as? String ?? "").contains("Cropped"))
        expectFourColorImage(in: photo)
        photo.tap(); openSelectedObject(in: app)
        tap("editor-image-crop", in: app)
        bringIntoView(right, in: app)
        XCTAssertEqual(right.value as? String, originalRight, "Cancel must discard the draft crop")
        right.adjust(toNormalizedSliderPosition: 0.45)
        // Native thumb travel depends on the slider's physical width. Record
        // the actual portrait value being applied, rather than a separate
        // landscape drag's value, and compare it exactly after reopening.
        let chosenRight = right.value as? String
        let keptRight = Double(chosenRight ?? "") ?? .nan
        XCTAssertGreaterThan(keptRight, 0.25)
        XCTAssertLessThan(keptRight, 0.5)
        tap("image-crop-apply", in: app)
        expectContains("Cropped", on: photo)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Crop Image")
        expectLeftImageHalf(in: photo)
        capture("Nondestructive rectangle crop of the four-color original", in: app)
        photo.tap(); openSelectedObject(in: app)
        tap("editor-selection-lock", in: app)
        expectContains("Locked", on: photo)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: reopened)
        let savedPhoto = firstObject("image-", in: reopened)
        XCTAssertTrue(savedPhoto.waitForExistence(timeout: 5))
        XCTAssertTrue((savedPhoto.value as? String ?? "").contains("Cropped"))
        XCTAssertTrue((savedPhoto.value as? String ?? "").contains("Locked"))
        expectLeftImageHalf(in: savedPhoto)
        tap("editor-mode-select", in: reopened)
        savedPhoto.tap(); openSelectedObject(in: reopened)
        tap("editor-selection-unlock", in: reopened)
        savedPhoto.tap(); openSelectedObject(in: reopened)
        tap("editor-image-crop", in: reopened)
        let savedRight = reopened.sliders["image-crop-right"]
        bringIntoView(savedRight, in: reopened)
        XCTAssertEqual(savedRight.value as? String, chosenRight)
        tap("image-crop-reset", in: reopened)
        tap("image-crop-apply", in: reopened)
        XCTAssertEqual(reopened.buttons["editor-undo"].label, "Undo Reset Crop")
        XCTAssertFalse((savedPhoto.value as? String ?? "").contains("Cropped"))
        expectFourColorImage(in: savedPhoto)
        tap("editor-undo", in: reopened)
        expectContains("Cropped", on: savedPhoto)
        expectLeftImageHalf(in: savedPhoto)
        capture("Reset crop preserves the original and supports undo", in: reopened)
    }

    private func expectLeftImageHalf(in photo: XCUIElement) {
        // These points are inside the cropped image. In the full original,
        // x=0.55 would be green/yellow, proving the right half was removed.
        expectRenderedColors([(CGPoint(x: 0.45, y: 0.25), [255, 0, 0]),
            (CGPoint(x: 0.55, y: 0.25), [255, 0, 0]),
            (CGPoint(x: 0.45, y: 0.75), [0, 0, 255]),
            (CGPoint(x: 0.55, y: 0.75), [0, 0, 255])], in: photo)
    }

    func testFreehandImageMaskCanBeDrawnClearedAndSaved() {
        let app = launch(extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: app)
        tap("editor-mode-select", in: app)
        let photo = firstObject("image-", in: app)
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        photo.tap(); openSelectedObject(in: app)
        tap("editor-image-crop", in: app)
        tap("Freehand", in: app)
        let preview = app.descendants(matching: .any).matching(identifier: "image-crop-preview").firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 5))
        drawTriangle(on: preview)
        XCTAssertTrue(app.buttons["image-crop-apply"].isEnabled)
        tap("image-crop-clear-outline", in: app)
        XCTAssertFalse(app.buttons["image-crop-apply"].isEnabled)
        drawTriangle(on: preview)
        XCTAssertTrue(app.buttons["image-crop-apply"].isEnabled)
        capture("Freehand image outline before applying the real mask", in: app)
        tap("image-crop-apply", in: app)
        expectContains("Cropped", on: photo)
        capture("Freehand image mask changes actual rendered content", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true, extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: reopened)
        tap("editor-mode-select", in: reopened)
        let savedPhoto = firstObject("image-", in: reopened)
        XCTAssertTrue(savedPhoto.waitForExistence(timeout: 5))
        expectContains("Cropped", on: savedPhoto)
        savedPhoto.tap(); openSelectedObject(in: reopened)
        tap("editor-image-crop", in: reopened)
        let freehand = reopened.buttons["Freehand"]
        XCTAssertTrue(freehand.isSelected)
        let savedPreview = reopened.descendants(matching: .any).matching(identifier: "image-crop-preview").firstMatch
        XCTAssertNotEqual(savedPreview.value as? String, "0 outline points")
        XCTAssertTrue(reopened.buttons["image-crop-apply"].isEnabled)
        tap("image-crop-cancel", in: reopened)
        capture("Reopened freehand crop retains its saved outline", in: reopened)
    }

    func testWhiteboardLockedShapeStyleConnectionsAndPhotoCropStayDisabledAfterRestart() {
        let app = launch(extraArguments: ["-uiTestingImageFixture"])
        tap("note-tile-Image editing fixture", in: app)
        let sourcePhoto = firstObject("image-", in: app)
        XCTAssertTrue(sourcePhoto.waitForExistence(timeout: 5))
        savePhotoForBoard(sourcePhoto, in: app)
        tap("editor-back", in: app)
        tap("library-add-button", in: app); tap("create-whiteboard", in: app)
        XCTAssertTrue(app.scrollViews["whiteboard-canvas"].waitForExistence(timeout: 10))
        tap("whiteboard-more", in: app); tap("Rename", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: "Whiteboard locked editing")
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
        tap("whiteboard-insert", in: app); tap("whiteboard-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap("Arrow", in: app)
        let label = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        bringIntoView(label, in: app)
        label.tap(); label.typeText("Board arrow")
        tap("shape-picker-add", in: app)
        let arrow = firstObject("shape-", in: app)
        XCTAssertTrue(arrow.waitForExistence(timeout: 5))
        arrow.tap(); tap("whiteboard-more", in: app)
        XCTAssertTrue(app.buttons["whiteboard-shape-style"].isEnabled)
        XCTAssertTrue(app.buttons["whiteboard-shape-connections"].isEnabled)
        tap("whiteboard-selection-lock", in: app)
        expectContains("Locked", on: arrow)
        tap("whiteboard-more", in: app)
        XCTAssertFalse(app.buttons["whiteboard-shape-style"].isEnabled)
        XCTAssertFalse(app.buttons["whiteboard-shape-connections"].isEnabled)
        capture("Locked whiteboard arrow disables style and connections", in: app)
        tap("whiteboard-selection-unlock", in: app)
        tap("whiteboard-more", in: app); tap("whiteboard-selection-lock", in: app)
        tap("whiteboard-insert", in: app); tap("whiteboard-saved-elements", in: app)
        tap("saved-element-Board crop source", in: app)
        let photo = firstObject("image-", in: app)
        XCTAssertTrue(photo.waitForExistence(timeout: 5))
        tap("whiteboard-mode-select", in: app); photo.tap()
        tap("whiteboard-more", in: app)
        XCTAssertTrue(app.buttons["whiteboard-image-crop"].isEnabled)
        tap("whiteboard-selection-lock", in: app)
        expectContains("Locked", on: photo)
        tap("whiteboard-more", in: app)
        XCTAssertFalse(app.buttons["whiteboard-image-crop"].isEnabled)
        capture("Locked whiteboard photo disables cropping", in: app)
        tap("whiteboard-selection-unlock", in: app)
        tap("whiteboard-more", in: app); tap("whiteboard-selection-lock", in: app)
        tap("whiteboard-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Whiteboard locked editing", in: reopened)
        expectContains("Locked", on: firstObject("shape-", in: reopened))
        let savedPhoto = firstObject("image-", in: reopened)
        expectContains("Locked", on: savedPhoto)
        tap("whiteboard-mode-select", in: reopened); savedPhoto.tap()
        tap("whiteboard-more", in: reopened)
        XCTAssertFalse(reopened.buttons["whiteboard-image-crop"].isEnabled)
        capture("Saved whiteboard locks retain the disabled crop action", in: reopened)
    }

    private func exerciseShapeTypes(_ types: [String]) {
        let title = types.joined(separator: " ") + " shape acceptance"
        let app = launch()
        createQuickNote(in: app); rename(title, in: app)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap(types[0], in: app)
        tap("shape-picker-cancel", in: app)
        XCTAssertEqual(app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).count, 0,
                       "Cancel must not insert the configured shape")
        var geometry: [String: CGRect] = [:]
        for (index, type) in types.enumerated() {
            tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
            tap("shape-type-picker", in: app); tap(type, in: app)
            tap("shape-picker-add", in: app)
            let shape = shapeOfType(type, in: app)
            XCTAssertTrue(shape.waitForExistence(timeout: 5), "The actual canvas shape must use the chosen type")
            tap("editor-mode-select", in: app)
            shape.tap()
            let paper = app.images["page-surface-1"]
            let y = types.count == 3 ? [0.23, 0.5, 0.77][index] : [0.3, 0.7][index]
            shape.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.05,
                thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)))
            let normalized = normalizedShapeFrame(shape, in: app)
            XCTAssertGreaterThan(normalized.width, 0.05)
            XCTAssertGreaterThan(normalized.height, 0.01)
            XCTAssertEqual(normalized.midY, y, accuracy: 0.025,
                           "Each rendered path must occupy its separate visible row")
            geometry[type] = normalized
        }
        XCTAssertEqual(app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).count, types.count)
        tap("editor-mode-view", in: app)
        capture("Actual distinct shape paths: " + types.joined(separator: ", "), in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-" + title, in: reopened)
        XCTAssertEqual(reopened.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-")).count, types.count)
        for type in types {
            let saved = shapeOfType(type, in: reopened)
            XCTAssertTrue(saved.waitForExistence(timeout: 5))
            guard let before = geometry[type] else { XCTFail("Missing original geometry"); continue }
            let after = normalizedShapeFrame(saved, in: reopened)
            XCTAssertEqual(after.midX, before.midX, accuracy: 0.01)
            XCTAssertEqual(after.midY, before.midY, accuracy: 0.01)
            XCTAssertEqual(after.width, before.width, accuracy: 0.01)
            XCTAssertEqual(after.height, before.height, accuracy: 0.01)
        }
        capture("Saved distinct shape paths after restart: " + types.joined(separator: ", "), in: reopened)
    }

    private func shapeOfType(_ type: String, in app: XCUIApplication) -> XCUIElement {
        app.images.matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH %@", type + " shape", "shape-")).firstMatch
    }

    private func normalizedShapeFrame(_ shape: XCUIElement, in app: XCUIApplication) -> CGRect {
        let paper = app.images["page-surface-1"].frame
        let frame = shape.frame
        XCTAssertGreaterThan(paper.width, 0); XCTAssertGreaterThan(paper.height, 0)
        return CGRect(x: (frame.minX - paper.minX) / max(1, paper.width),
                      y: (frame.minY - paper.minY) / max(1, paper.height),
                      width: frame.width / max(1, paper.width), height: frame.height / max(1, paper.height))
    }

    private func incrementShapeStepper(_ id: String, times: Int, in app: XCUIApplication) {
        let stepper = app.steppers[id]
        bringIntoView(stepper, in: app)
        let named = stepper.buttons["Increment"]
        let increment = named.exists ? named : stepper.buttons.element(boundBy: 1)
        XCTAssertTrue(increment.exists && increment.isHittable)
        for _ in 0..<times { increment.tap() }
    }

    private func assertShapeStepper(_ id: String, title: String, equals expected: Double, in app: XCUIApplication) {
        let stepper = app.steppers[id]
        bringIntoView(stepper, in: app)
        let text = ([stepper.label, stepper.value as? String ?? ""] + stepper.staticTexts.allElementsBoundByIndex.map(\.label)).joined(separator: " ")
        let pattern = title + #":?\s*([0-9]+(?:\.[0-9]+)?)\s*pt"#
        guard let expression = try? NSRegularExpression(pattern: pattern),
              let match = expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let number = Double((text as NSString).substring(with: match.range(at: 1))) else {
            XCTFail("Read the actual shape stepper value: " + text); return
        }
        XCTAssertEqual(number, expected, accuracy: 0.01)
    }

    private func chooseShapePattern(_ pattern: String, in app: XCUIApplication) {
        let picker = app.buttons["shape-border-pattern"]
        bringIntoView(picker, in: app)
        tap("shape-border-pattern", in: app); tap(pattern, in: app)
    }

    /// Operates Apple's actual color sheet, without changing the app's bound model directly.
    private func nativeShapeColor(_ id: String, set hex: String? = nil, expect expected: String? = nil,
                                  in app: XCUIApplication) -> Bool {
        NativeColorPickerInteraction.choose(id, set: hex, expect: expected,
            formTitle: "Shape Style", formAction: "shape-style-done", in: app,
            reveal: { self.bringIntoView($0, in: app) })
    }

    private func assertRenderedShapeColors(_ shape: XCUIElement, in app: XCUIApplication) throws {
        let image = try XCTUnwrap(app.screenshot().image.cgImage)
        let window = interactionWindow(in: app).frame
        let scaleX = CGFloat(image.width) / window.width, scaleY = CGFloat(image.height) / window.height
        let frame = shape.frame
        let pixels = CGRect(x: (frame.minX - window.minX) * scaleX, y: (frame.minY - window.minY) * scaleY,
                            width: frame.width * scaleX, height: frame.height * scaleY).integral
        let crop = try XCTUnwrap(image.cropping(to: pixels))
        var bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try XCTUnwrap(CGContext(data: storage.baseAddress, width: crop.width, height: crop.height,
                bitsPerComponent: 8, bytesPerRow: crop.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: CGFloat(crop.width), height: CGFloat(crop.height)))
        }
        var red = 0, green = 0, blue = 0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            if bytes[index] > 180 && bytes[index + 1] < 80 && bytes[index + 2] < 80 { red += 1 }
            if bytes[index] < 80 && bytes[index + 1] > 180 && bytes[index + 2] < 80 { green += 1 }
            if bytes[index] < 80 && bytes[index + 1] < 80 && bytes[index + 2] > 180 { blue += 1 }
        }
        XCTAssertGreaterThan(red, 10, "The actual rectangle border must render the chosen red")
        XCTAssertGreaterThan(green, 30, "The actual rectangle interior must render the chosen green")
        XCTAssertGreaterThan(blue, 5, "The unselected rectangle label must render the chosen blue")
    }

    private func setShapeFill(_ enabled: Bool, in app: XCUIApplication) {
        let toggle = app.switches["shape-fill-toggle"]
        bringIntoView(toggle, in: app)
        // The SwiftUI Switch AX frame includes its inert label. Keep its full
        // row above the home indicator/keyboard and tap the trailing track.
        var fullyVisible = false
        for _ in 0..<6 {
            let window = interactionWindow(in: app).frame
            let bar = app.navigationBars["Shape Style"]
            let top = max(window.minY + 2, bar.exists ? bar.frame.maxY + 4 : window.minY + 2)
            var bottom = window.maxY - 34
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.isHittable {
                bottom = min(bottom, keyboard.frame.minY - 4)
            }
            let visible = CGRect(x: window.minX + 2, y: top, width: window.width - 4, height: max(0, bottom - top))
            if toggle.exists && toggle.isHittable && visible.contains(toggle.frame) {
                fullyVisible = true
                break
            }
            if toggle.exists && toggle.frame.minY < visible.minY { app.swipeDown() }
            else { app.swipeUp() }
        }
        XCTAssertTrue(fullyVisible, "The complete Fill Shape control must be visible above the keyboard and home indicator")
        if (toggle.value as? String == "1") != enabled {
            let width = toggle.frame.width
            toggle.coordinate(withNormalizedOffset: CGVector(dx: max(0.5, 1 - 26 / max(width, 1)), dy: 0.5)).tap()
        }
        XCTAssertEqual(toggle.value as? String, enabled ? "1" : "0")
    }

    private func assertShapeStyle(width: Double, pattern: String, fill: Bool, labelSize: Double, in app: XCUIApplication) {
        assertShapeStepper("shape-border-width", title: "Width", equals: width, in: app)
        let picker = app.buttons["shape-border-pattern"]
        bringIntoView(picker, in: app)
        XCTAssertTrue((picker.label + " " + (picker.value as? String ?? "")).contains(pattern))
        let toggle = app.switches["shape-fill-toggle"]
        bringIntoView(toggle, in: app)
        XCTAssertEqual(toggle.value as? String, fill ? "1" : "0")
        assertShapeStepper("shape-label-size", title: "Size", equals: labelSize, in: app)
    }

    private func savePhotoForBoard(_ photo: XCUIElement, in app: XCUIApplication) {
        let frame = photo.frame
        tap("editor-mode-select", in: app)
        tap("editor-more", in: app); tap("editor-writing", in: app); tap("editor-canvas-selection", in: app)
        tap("editor-lasso-rectangle", in: app)
        let paper = app.images["page-surface-1"]
        let origin = paper.coordinate(withNormalizedOffset: .zero)
        let bounds = paper.frame
        let start = origin.withOffset(CGVector(dx: max(1, frame.minX - bounds.minX - 10), dy: max(1, frame.minY - bounds.minY - 10)))
        let end = origin.withOffset(CGVector(dx: min(bounds.width - 1, frame.maxX - bounds.minX + 10), dy: min(bounds.height - 1, frame.maxY - bounds.minY + 10)))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertEqual(app.images["canvas-mixed-selection"].value as? String, "0 strokes, 1 objects")
        tap("editor-more", in: app); tap("editor-writing", in: app); tap("editor-canvas-selection", in: app)
        tap("editor-selection-save-element", in: app)
        let name = app.textFields["save-element-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Board crop source")
        tap("save-element-save", in: app)
        XCTAssertTrue(name.waitForNonExistence(timeout: 5))
    }

    private func drawTriangle(on preview: XCUIElement) {
        let first = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.25))
        let second = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.25))
        let third = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
        first.press(forDuration: 0.05, thenDragTo: second)
        second.press(forDuration: 0.05, thenDragTo: third)
        third.press(forDuration: 0.05, thenDragTo: first)
    }

    private func firstObject(_ prefix: String, in app: XCUIApplication) -> XCUIElement {
        app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    private func rename(_ title: String, in app: XCUIApplication) {
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: title)
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
    }

    private func openSelectedObject(in app: XCUIApplication) {
        tap("editor-more", in: app)
        tap("editor-selected-object", in: app)
    }

    private func bringIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable)
    }

    private func expectValue(_ value: String, on element: XCUIElement) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    private func expectContains(_ value: String, on element: XCUIElement) {
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 5), .completed)
    }

    private func pagePosition(of element: XCUIElement, in app: XCUIApplication) -> CGPoint {
        let paper = app.images["page-surface-1"].frame
        let frame = element.frame
        return CGPoint(x: (frame.midX - paper.minX) / paper.width, y: (frame.midY - paper.minY) / paper.height)
    }

    private func dismissMenu(in app: XCUIApplication) {
        let paper = app.images["page-surface-1"]
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.95)).tap()
        XCTAssertTrue(app.buttons["editor-selection-delete"].waitForNonExistence(timeout: 5))
    }
}
