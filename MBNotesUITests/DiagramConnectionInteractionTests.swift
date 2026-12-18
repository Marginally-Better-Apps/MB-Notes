import XCTest
import UIKit

final class DiagramConnectionInteractionTests: CanvasSelectionInteractionCase {
    func testMixedConnectedGroupTransformDuplicateRemapsInternalTargetsAndSavedUndo() throws {
        let app = launch(extraArguments: ["-uiTestingResetWritingTools"])
        createQuickNote(in: app); rename("Mixed connected group acceptance", in: app)
        let (source, destination, arrow) = duplicateLabelDiagram(in: app)
        configure("ballpoint", in: app); drawLine(y: 0.22, in: app)
        let ink = try expectDrawing(in: app) { $0.count == 1 }
        try selectVisible(in: app)
        expectSelection(strokes: 1, objects: 3, in: app)
        selectionMenu("selection-move-right", in: app, submenu: "Transform")
        _ = try expectDrawing(in: app) { $0.count == 1 && abs($0.strokes[0].first.x - ink.strokes[0].first.x - 20) < 1 }
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        let originalSource = normalizedFrame(source, in: app), originalArrow = normalizedFrame(arrow, in: app)
        let originalIDs = Set([source.identifier, destination.identifier, arrow.identifier])
        selectionMenu("selection-duplicate-content", in: app)
        _ = try expectDrawing(in: app) { $0.count == 2 }
        expectSelection(strokes: 1, objects: 3, in: app)
        let copies = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@", "shape-"))
            .allElementsBoundByIndex.map { app.images[$0.identifier] }.filter { !originalIDs.contains($0.identifier) }
        XCTAssertEqual(copies.count, 3)
        let nodes = copies.filter { $0.value as? String == "Step" }.sorted { $0.frame.midX < $1.frame.midX }
        guard nodes.count == 2, let copiedArrow = copies.first(where: { $0.label == "Arrow shape" }) else {
            XCTFail("The real duplicate must contain two independently identified nodes and an arrow"); return
        }
        let copiedSource = nodes[0], copiedDestination = nodes[1]
        assertAttachedEndpoints(arrow: copiedArrow, source: copiedSource, destination: copiedDestination)
        selectionMenu("selection-move-right", in: app, submenu: "Transform")
        assertSameGeometry(normalizedFrame(source, in: app), originalSource)
        assertSameGeometry(normalizedFrame(arrow, in: app), originalArrow)
        assertAttachedEndpoints(arrow: copiedArrow, source: copiedSource, destination: copiedDestination)
        tap("editor-mode-select", in: app)
        copiedArrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        assertConnection("start-target", contains: "3. Step", in: app)
        assertConnection("end-target", contains: "4. Step", in: app)
        tap("shape-connections-cancel", in: app)
        let beforeTargetMove = normalizedFrame(copiedArrow, in: app)
        move(copiedSource, dx: -15)
        assertAttachedEndpoints(arrow: copiedArrow, source: copiedSource, destination: copiedDestination)
        assertSameGeometry(normalizedFrame(arrow, in: app), originalArrow)
        XCTAssertGreaterThan(normalizedFrame(copiedArrow, in: app).width, beforeTargetMove.width + 0.005)
        tap("editor-undo", in: app)
        assertSameGeometry(normalizedFrame(copiedArrow, in: app), beforeTargetMove)
        tap("editor-redo", in: app)
        assertAttachedEndpoints(arrow: copiedArrow, source: copiedSource, destination: copiedDestination)
        let savedIDs = [source.identifier, destination.identifier, arrow.identifier,
                        copiedSource.identifier, copiedDestination.identifier, copiedArrow.identifier]
        capture("Mixed ink diagram duplicate follows its own indexed nodes while original stays fixed", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Mixed connected group acceptance", in: reopened)
        let saved = savedIDs.map { reopened.images[$0] }
        XCTAssertTrue(saved[5].waitForExistence(timeout: 5))
        _ = try expectDrawing(in: reopened) { $0.count == 2 }
        assertAttachedEndpoints(arrow: saved[2], source: saved[0], destination: saved[1])
        assertAttachedEndpoints(arrow: saved[5], source: saved[3], destination: saved[4])
        tap("editor-undo", in: reopened)
        assertSameGeometry(normalizedFrame(saved[5], in: reopened), beforeTargetMove)
        assertAttachedEndpoints(arrow: saved[5], source: saved[3], destination: saved[4])
        assertSameGeometry(normalizedFrame(saved[2], in: reopened), originalArrow)
        capture("Saved mixed duplicate keeps internal attachments and one durable target-move Undo", in: reopened)
        tap("editor-undo", in: reopened) // Undo the duplicated group's Move Right.
        assertAttachedEndpoints(arrow: saved[5], source: saved[3], destination: saved[4])
        tap("editor-undo", in: reopened) // Undo the whole mixed duplication.
        _ = try expectDrawing(in: reopened) { $0.count == 1 }
        XCTAssertTrue(saved[5].waitForNonExistence(timeout: 5))
        XCTAssertFalse(saved[3].exists); XCTAssertFalse(saved[4].exists)
        assertAttachedEndpoints(arrow: saved[2], source: saved[0], destination: saved[1])
        tap("editor-redo", in: reopened)
        _ = try expectDrawing(in: reopened) { $0.count == 2 }
        XCTAssertTrue(saved[5].waitForExistence(timeout: 5))
        assertAttachedEndpoints(arrow: saved[5], source: saved[3], destination: saved[4])
        capture("Durable duplication Undo removes the entire copied ink diagram and Redo restores its own targets", in: reopened)
    }

    func testArrowOnlySelectionTransformAndDuplicateDetachExternalTargetsAcrossRestart() throws {
        let app = launch()
        createQuickNote(in: app); rename("External connector selection acceptance", in: app)
        let (source, destination, arrow) = duplicateLabelDiagram(in: app)
        let initial = normalizedFrame(arrow, in: app)
        try selectOnlyArrow(arrow, in: app)
        selectionMenu("selection-move-right", in: app, submenu: "Transform")
        let shifted = normalizedFrame(arrow, in: app)
        XCTAssertGreaterThan(shifted.midX, initial.midX + 0.005)
        tap("editor-undo", in: app)
        assertSameGeometry(normalizedFrame(arrow, in: app), initial)
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        tap("editor-redo", in: app)
        assertSameGeometry(normalizedFrame(arrow, in: app), shifted)
        tap("editor-mode-select", in: app)
        assertDetached(arrow, in: app)
        tap("editor-undo", in: app) // Restore attachments before testing arrow-only duplication.
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        try selectOnlyArrow(arrow, in: app)
        selectionMenu("selection-duplicate-content", in: app)
        expectSelection(strokes: 0, objects: 1, in: app)
        let arrows = app.images.matching(NSPredicate(format: "label == %@", "Arrow shape"))
            .allElementsBoundByIndex.map { app.images[$0.identifier] }
        XCTAssertEqual(arrows.count, 2)
        guard let copy = arrows.first(where: { $0.identifier != arrow.identifier }) else {
            XCTFail("The actual arrow-only duplicate must receive a new identity"); return
        }
        tap("editor-mode-select", in: app)
        assertDetached(copy, in: app)
        let copiedFrame = normalizedFrame(copy, in: app)
        move(source, dx: -15)
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        assertSameGeometry(normalizedFrame(copy, in: app), copiedFrame)
        capture("Duplicating an attached arrow detaches its external targets while original still follows", in: app)
        tap("editor-undo", in: app)
        assertSameGeometry(normalizedFrame(arrow, in: app), initial)
        try selectOnlyArrow(arrow, in: app)
        selectionMenu("selection-move-right", in: app, submenu: "Transform")
        assertSameGeometry(normalizedFrame(arrow, in: app), shifted)
        tap("editor-mode-select", in: app)
        assertDetached(arrow, in: app)
        move(source, dx: -15)
        assertSameGeometry(normalizedFrame(arrow, in: app), shifted)
        assertSameGeometry(normalizedFrame(copy, in: app), copiedFrame)
        let ids = [source.identifier, arrow.identifier, copy.identifier]
        let movedSource = normalizedFrame(source, in: app)
        capture("Arrow-only transform and duplicate stay independent of external diagram targets", in: app)
        tap("editor-back", in: app); app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-External connector selection acceptance", in: reopened)
        let savedSource = reopened.images[ids[0]], savedArrow = reopened.images[ids[1]], savedCopy = reopened.images[ids[2]]
        XCTAssertTrue(savedCopy.waitForExistence(timeout: 5))
        assertSameGeometry(normalizedFrame(savedArrow, in: reopened), shifted)
        assertSameGeometry(normalizedFrame(savedCopy, in: reopened), copiedFrame)
        tap("editor-undo", in: reopened)
        XCTAssertGreaterThan(normalizedFrame(savedSource, in: reopened).midX, movedSource.midX + 0.005)
        assertSameGeometry(normalizedFrame(savedArrow, in: reopened), shifted)
        assertSameGeometry(normalizedFrame(savedCopy, in: reopened), copiedFrame)
        tap("editor-mode-select", in: reopened)
        assertDetached(savedArrow, in: reopened); assertDetached(savedCopy, in: reopened)
        capture("Saved detached originals and copies preserve geometry through durable Undo", in: reopened)
    }

    private func duplicateLabelDiagram(in app: XCUIApplication) -> (XCUIElement, XCUIElement, XCUIElement) {
        insertShape(label: "Step", in: app)
        let source = shape(label: "Step", in: app)
        let sourceID = source.identifier
        move(source, dx: -source.frame.width * 0.7)
        insertShape(label: "Step", in: app)
        guard let destination = app.images.matching(NSPredicate(format: "value == %@ AND identifier BEGINSWITH %@", "Step", "shape-"))
            .allElementsBoundByIndex.map({ app.images[$0.identifier] }).first(where: { $0.identifier != sourceID }) else {
            XCTFail("A second real node must have its own identity"); return (source, source, source)
        }
        move(destination, dx: destination.frame.width * 0.7)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap("Arrow", in: app); tap("shape-picker-add", in: app)
        let arrow = identified(app.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch, in: app)
        arrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        tap("shape-connection-start-target", in: app)
        XCTAssertTrue(app.buttons["1. Step"].exists); XCTAssertTrue(app.buttons["2. Step"].exists)
        tap("1. Step", in: app)
        tap("shape-connection-end-target", in: app); tap("2. Step", in: app)
        tap("shape-connections-apply", in: app)
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        return (source, destination, arrow)
    }

    private func selectOnlyArrow(_ arrow: XCUIElement, in app: XCUIApplication) throws {
        selectionMenu("lasso-rectangle", in: app)
        let overlay = app.images["canvas-mixed-selection"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5))
        let frame = arrow.frame
        // Select the line's middle segment so neither external target intersects the lasso.
        // The upper part of its actual bounds also excludes a duplicate offset below it.
        let a = CGPoint(x: frame.minX + frame.width * 0.25, y: frame.minY + frame.height * 0.1)
        let b = CGPoint(x: frame.minX + frame.width * 0.75, y: frame.minY + frame.height * 0.3)
        try NativeDrawingGesture.draw(points: [a, b], duration: 0.6)
        expectSelection(strokes: 0, objects: 1, in: app)
    }

    private func assertDetached(_ arrow: XCUIElement, in app: XCUIApplication) {
        arrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        assertConnection("start-target", contains: "Not Connected", in: app)
        assertConnection("end-target", contains: "Not Connected", in: app)
        tap("shape-connections-cancel", in: app)
    }

    func testNondefaultEdgesDisconnectUndoAndSavedDetachedGeometry() {
        let app = launch()
        createQuickNote(in: app); rename("Vertical disconnected diagram acceptance", in: app)
        insertShape(label: "Upper Step", in: app)
        let source = shape(label: "Upper Step", in: app)
        moveVertically(source, dy: -source.frame.height * 0.8)
        insertShape(label: "Lower Step", in: app)
        let destination = shape(label: "Lower Step", in: app)
        moveVertically(destination, dy: destination.frame.height * 0.8)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap("Arrow", in: app); tap("shape-picker-add", in: app)
        let arrow = identified(app.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch, in: app)
        arrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        tap("shape-connection-start-target", in: app); tap("1. Upper Step", in: app)
        tap("shape-connection-start-edge", in: app); tap("Bottom", in: app)
        tap("shape-connection-end-target", in: app); tap("2. Lower Step", in: app)
        tap("shape-connection-end-edge", in: app); tap("Top", in: app)
        tap("shape-connections-apply", in: app)
        assertVerticalEndpoints(arrow: arrow, source: source, destination: destination)
        capture("Arrow connects actual bottom and top edges", in: app)
        disconnect(arrow, in: app)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Disconnect Shapes")
        let detached = normalizedFrame(arrow, in: app)
        moveVertically(source, dy: -20)
        assertSameGeometry(normalizedFrame(arrow, in: app), detached)
        XCTAssertGreaterThan(arrow.frame.minY - source.frame.maxY, 12,
                             "A disconnected arrow must stop following its old target")
        tap("editor-undo", in: app)
        tap("editor-undo", in: app)
        assertVerticalEndpoints(arrow: arrow, source: source, destination: destination)
        moveVertically(source, dy: -20)
        assertVerticalEndpoints(arrow: arrow, source: source, destination: destination)
        capture("Undo restores real attachment behavior when the target moves again", in: app)
        arrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        assertConnection("start-target", contains: "1. Upper Step", in: app)
        assertConnection("start-edge", contains: "Bottom", in: app)
        assertConnection("end-target", contains: "2. Lower Step", in: app)
        assertConnection("end-edge", contains: "Top", in: app)
        tap("shape-connections-cancel", in: app)
        disconnect(arrow, in: app)
        let beforeRestart = normalizedFrame(arrow, in: app)
        capture("Detached vertical arrow preserves its last actual geometry", in: app)
        tap("editor-back", in: app); app.terminate()

        let reopened = launch(keepLibrary: true)
        tap("note-tile-Vertical disconnected diagram acceptance", in: reopened)
        let savedArrow = reopened.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch
        XCTAssertTrue(savedArrow.waitForExistence(timeout: 5))
        assertSameGeometry(normalizedFrame(savedArrow, in: reopened), beforeRestart)
        tap("editor-mode-select", in: reopened)
        moveVertically(shape(label: "Upper Step", in: reopened), dy: -20)
        assertSameGeometry(normalizedFrame(savedArrow, in: reopened), beforeRestart)
        savedArrow.tap(); openObject(in: reopened); tap("editor-shape-connections", in: reopened)
        assertConnection("start-target", contains: "Not Connected", in: reopened)
        assertConnection("end-target", contains: "Not Connected", in: reopened)
        XCTAssertFalse(reopened.buttons["shape-connection-start-edge"].exists)
        XCTAssertFalse(reopened.buttons["shape-connection-end-edge"].exists)
        tap("shape-connections-cancel", in: reopened)
        capture("Saved detached arrow stays independent when the old target moves", in: reopened)
    }

    func testAttachedArrowFollowsRealShapeMovementAndSavedConnections() {
        let app = launch()
        createQuickNote(in: app)
        rename("Connected diagram acceptance", in: app)
        insertShape(label: "Source Step", in: app)
        let source = shape(label: "Source Step", in: app)
        move(source, dx: -source.frame.width * 0.7)
        insertShape(label: "Destination Step", in: app)
        let destination = shape(label: "Destination Step", in: app)
        move(destination, dx: destination.frame.width * 0.7)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap("Arrow", in: app)
        tap("shape-picker-add", in: app)
        let arrow = identified(app.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch, in: app)
        arrow.tap(); openObject(in: app)
        tap("editor-shape-connections", in: app)
        tap("shape-connection-start-target", in: app); tap("1. Source Step", in: app)
        tap("shape-connection-end-target", in: app); tap("2. Destination Step", in: app)
        tap("shape-connections-apply", in: app)
        XCTAssertTrue(app.buttons["shape-connections-apply"].waitForNonExistence(timeout: 5))
        let before = arrow.frame
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        move(source, dx: -25)
        let followed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in arrow.frame.width > before.width + 10 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [followed], timeout: 5), .completed,
                       "The actual arrow must remain attached as its source moves")
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        capture("Arrow endpoints follow the moved source edge", in: app)
        tap("editor-undo", in: app)
        let undone = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(arrow.frame.width - before.width) < 2 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [undone], timeout: 5), .completed,
                       "Undo must restore the shape and attached arrow in the same transaction")
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        capture("Undo restores both the shape and attached arrow", in: app)
        tap("editor-redo", in: app)
        let redone = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in arrow.frame.width > before.width + 10 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [redone], timeout: 5), .completed)
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        let moved = arrow.frame
        source.tap()
        let beforeResize = source.frame
        // A horizontal corner drag preserves this fixture's horizontal endpoint
        // relation. A native two-finger pinch can also legitimately rotate art.
        let corner = CGPoint(x: beforeResize.maxX, y: beforeResize.maxY)
        XCTAssertNoThrow(try performDiagramPointerDrag(from: corner,
            to: CGPoint(x: corner.x + 12, y: corner.y), in: app))
        let resizeFinished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            abs(source.frame.width - beforeResize.width - 12) <= 2
                && app.buttons["editor-undo"].label == "Undo Resize"
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resizeFinished], timeout: 5), .completed)
        XCTAssertEqual(source.frame.width - beforeResize.width, 12, accuracy: 2, "Resize the actual attached source using its corner handle")
        XCTAssertEqual(source.frame.minX, beforeResize.minX, accuracy: 2)
        XCTAssertEqual(source.frame.height, beforeResize.height, accuracy: 2)
        XCTAssertEqual(source.frame.midY, beforeResize.midY, accuracy: 2)
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Resize", "Commit the real resize before checking attached geometry")
        let resized = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in abs(arrow.frame.width - moved.width) > 3 }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [resized], timeout: 5), .completed,
                       "Resizing the attached shape must update the connector edge")
        assertAttachedEndpoints(arrow: arrow, source: source, destination: destination)
        capture("Arrow follows moved and resized diagram targets", in: app)
        tap("editor-back", in: app)
        app.terminate()
        let reopened = launch(keepLibrary: true)
        tap("note-tile-Connected diagram acceptance", in: reopened)
        let savedArrow = identified(reopened.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch, in: reopened)
        XCTAssertTrue(shape(label: "Source Step", in: reopened).exists)
        XCTAssertTrue(shape(label: "Destination Step", in: reopened).exists)
        assertAttachedEndpoints(arrow: savedArrow, source: shape(label: "Source Step", in: reopened),
                                destination: shape(label: "Destination Step", in: reopened))
        capture("Restart preserves the actual attached arrow endpoints", in: reopened)
        tap("editor-mode-select", in: reopened)
        savedArrow.tap(); openObject(in: reopened)
        tap("editor-shape-connections", in: reopened)
        let start = reopened.descendants(matching: .any).matching(identifier: "shape-connection-start-target").firstMatch
        let end = reopened.descendants(matching: .any).matching(identifier: "shape-connection-end-target").firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue((start.label + " " + (start.value as? String ?? "")).contains("1. Source Step"))
        XCTAssertTrue((end.label + " " + (end.value as? String ?? "")).contains("2. Destination Step"))
        tap("shape-connections-cancel", in: reopened)
        capture("Saved diagram keeps both named endpoint attachments", in: reopened)
    }

    private func insertShape(label: String, in app: XCUIApplication) {
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        let field = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
        for _ in 0..<6 { if field.exists && field.isHittable { break }; app.swipeUp() }
        XCTAssertTrue(field.exists && field.isHittable)
        field.tap(); field.typeText(label)
        tap("shape-picker-add", in: app)
        _ = shape(label: label, in: app)
    }
    private func shape(label: String, in app: XCUIApplication) -> XCUIElement {
        identified(app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND value == %@", "shape-", label)).firstMatch, in: app)
    }
    private func identified(_ candidate: XCUIElement, in app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(candidate.exists || candidate.waitForExistence(timeout: 5))
        let identifier = candidate.identifier
        XCTAssertTrue(identifier.hasPrefix("shape-"), "Diagram objects expose a durable element identity")
        return app.images[identifier]
    }
    private func move(_ element: XCUIElement, dx: CGFloat) {
        element.tap()
        let before = element.frame
        let start = CGPoint(x: before.midX, y: before.midY)
        XCTAssertNoThrow(try performDiagramPointerDrag(from: start,
            to: CGPoint(x: start.x + dx, y: start.y), in: XCUIApplication()))
        expectMoveToFinish(element, from: before, delta: CGVector(dx: dx, dy: 0))
        XCTAssertEqual(element.frame.midX - before.midX, dx, accuracy: 2, "Move the actual diagram target by the requested screen distance")
        XCTAssertEqual(element.frame.midY, before.midY, accuracy: 2, "Horizontal movement must preserve the target's vertical position")
        XCTAssertEqual(XCUIApplication().buttons["editor-undo"].label, "Undo Move", "A real target move must commit before any caller taps Undo")
    }

    private func moveVertically(_ element: XCUIElement, dy: CGFloat) {
        element.tap()
        let before = element.frame
        let start = CGPoint(x: before.midX, y: before.midY)
        XCTAssertNoThrow(try performDiagramPointerDrag(from: start,
            to: CGPoint(x: start.x, y: start.y + dy), in: XCUIApplication()))
        expectMoveToFinish(element, from: before, delta: CGVector(dx: 0, dy: dy))
        XCTAssertEqual(element.frame.midY - before.midY, dy, accuracy: 2, "Move the real diagram target")
        XCTAssertEqual(element.frame.midX, before.midX, accuracy: 2, "Vertical movement must preserve the target's horizontal position")
        XCTAssertEqual(XCUIApplication().buttons["editor-undo"].label, "Undo Move", "A real target move must commit before any caller taps Undo")
    }

    private func expectMoveToFinish(_ element: XCUIElement, from before: CGRect, delta: CGVector) {
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = element.frame
            return abs(frame.midX - before.midX - delta.dx) <= 2
                && abs(frame.midY - before.midY - delta.dy) <= 2
                && abs(frame.width - before.width) <= 2 && abs(frame.height - before.height) <= 2
                && XCUIApplication().buttons["editor-undo"].label == "Undo Move"
        }, object: nil)
        let result = XCTWaiter.wait(for: [finished], timeout: 5)
        if result != .completed {
            let details = XCTAttachment(string: "Node \(element.identifier) before=\(before) after=\(element.frame) requested delta=\(delta)")
            details.name = "Connected diagram displacement"
            details.lifetime = .keepAlways
            add(details)
            capture("Connected diagram node failed its exact movement or history commit", in: XCUIApplication())
        }
        XCTAssertEqual(result, .completed, "Wait for the exact native geometry and committed Move history")
    }

    private func disconnect(_ arrow: XCUIElement, in app: XCUIApplication) {
        arrow.tap(); openObject(in: app); tap("editor-shape-connections", in: app)
        tap("shape-connection-start-target", in: app); tap("Not Connected", in: app)
        tap("shape-connection-end-target", in: app); tap("Not Connected", in: app)
        tap("shape-connections-apply", in: app)
        XCTAssertTrue(app.buttons["shape-connections-apply"].waitForNonExistence(timeout: 5))
    }

    private func assertConnection(_ name: String, contains value: String, in app: XCUIApplication) {
        let picker = app.descendants(matching: .any).matching(identifier: "shape-connection-" + name).firstMatch
        XCTAssertTrue(picker.exists)
        XCTAssertTrue((picker.label + " " + (picker.value as? String ?? "")).contains(value))
    }

    private func normalizedFrame(_ element: XCUIElement, in app: XCUIApplication) -> CGRect {
        let paper = app.images["page-surface-1"].frame
        let frame = element.frame
        return CGRect(x: (frame.minX - paper.minX) / max(1, paper.width),
                      y: (frame.minY - paper.minY) / max(1, paper.height),
                      width: frame.width / max(1, paper.width), height: frame.height / max(1, paper.height))
    }

    private func assertSameGeometry(_ actual: CGRect, _ expected: CGRect) {
        XCTAssertEqual(actual.midX, expected.midX, accuracy: 0.01)
        XCTAssertEqual(actual.midY, expected.midY, accuracy: 0.01)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.01)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.01)
    }

    private func assertVerticalEndpoints(arrow: XCUIElement, source: XCUIElement, destination: XCUIElement) {
        XCTAssertLessThan(source.frame.maxY, destination.frame.minY)
        XCTAssertEqual(source.frame.midX, destination.frame.midX, accuracy: 3)
        XCTAssertEqual(arrow.frame.minY, source.frame.maxY, accuracy: 3)
        XCTAssertEqual(arrow.frame.maxY, destination.frame.minY, accuracy: 3)
        XCTAssertEqual(arrow.frame.midX, (source.frame.midX + destination.frame.midX) / 2, accuracy: 3)
    }
    private func assertAttachedEndpoints(arrow: XCUIElement, source: XCUIElement, destination: XCUIElement,
                                         file: StaticString = #filePath, line: UInt = #line) {
        let start = CGPoint(x: source.frame.maxX, y: source.frame.midY)
        let end = CGPoint(x: destination.frame.minX, y: destination.frame.midY)
        XCTAssertLessThan(start.x, end.x, "The test diagram has two separated targets", file: file, line: line)
        XCTAssertEqual(start.y, end.y, accuracy: 3, "This fixture uses horizontal endpoint attachments", file: file, line: line)
        // Accessibility bounds enclose the actual connector view, including its stroke padding.
        XCTAssertEqual(arrow.frame.minX, start.x, accuracy: 3, "Arrow starts at the source's right edge", file: file, line: line)
        XCTAssertEqual(arrow.frame.maxX, end.x, accuracy: 3, "Arrow ends at the destination's left edge", file: file, line: line)
        XCTAssertEqual(arrow.frame.midY, (start.y + end.y) / 2, accuracy: 3, file: file, line: line)
    }
    private func openObject(in app: XCUIApplication) {
        tap("editor-more", in: app); tap("editor-selected-object", in: app)
    }
    private func rename(_ title: String, in app: XCUIApplication) {
        tap("editor-more", in: app); tap("Rename…", in: app)
        replaceText(in: app.alerts.textFields.firstMatch, with: title)
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout: 5))
    }
}
