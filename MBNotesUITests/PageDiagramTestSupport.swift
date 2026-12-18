import XCTest
import UIKit

extension UIInteractionTestCase {
    func createPageDiagram(in app: XCUIApplication) throws -> (source: XCUIElement, destination: XCUIElement, arrow: XCUIElement) {
        func insertNode(_ label: String) -> XCUIElement {
            tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
            let field = app.descendants(matching: .any).matching(identifier: "shape-label-field").firstMatch
            for _ in 0..<6 { if field.exists && field.isHittable { break }; app.swipeUp() }
            XCTAssertTrue(field.exists && field.isHittable)
            field.tap(); field.typeText(label)
            tap("shape-picker-add", in: app)
            XCTAssertTrue(app.buttons["shape-picker-add"].waitForNonExistence(timeout: 5))
            let candidate = app.images.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND value == %@", "shape-", label)).firstMatch
            XCTAssertTrue(candidate.waitForExistence(timeout: 5))
            return app.images[candidate.identifier]
        }
        let source = insertNode("Page source")
        try movePageDiagramNode(source, dx: -source.frame.width * 0.7, in: app)
        let destination = insertNode("Page destination")
        try movePageDiagramNode(destination, dx: destination.frame.width * 0.7, in: app)
        tap("editor-insert", in: app); tap("editor-insert-shape", in: app)
        tap("shape-type-picker", in: app); tap("Arrow", in: app); tap("shape-picker-add", in: app)
        XCTAssertTrue(app.buttons["shape-picker-add"].waitForNonExistence(timeout: 5))
        let candidate = app.images.matching(NSPredicate(format: "label == %@", "Arrow shape")).firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        let arrow = app.images[candidate.identifier]
        arrow.tap()
        tap("editor-more", in: app); tap("editor-selected-object", in: app)
        tap("editor-shape-connections", in: app)
        tap("shape-connection-start-target", in: app); tap("1. Page source", in: app)
        tap("shape-connection-end-target", in: app); tap("2. Page destination", in: app)
        tap("shape-connections-apply", in: app)
        XCTAssertTrue(app.buttons["shape-connections-apply"].waitForNonExistence(timeout: 5))
        expectPageDiagramEndpoints(arrow, source: source, destination: destination)
        return (source, destination, arrow)
    }

    func movePageDiagramNode(_ element: XCUIElement, dx: CGFloat, in app: XCUIApplication) throws {
        element.tap()
        let before = element.frame
        let start = CGPoint(x: before.midX, y: before.midY)
        let end = CGPoint(x: start.x + dx, y: start.y)
        try performDiagramPointerDrag(from: start, to: end, in: app)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let frame = element.frame
            return abs(frame.midX - before.midX - dx) < 2 && abs(frame.midY - before.midY) < 2
                && abs(frame.width - before.width) < 2 && abs(frame.height - before.height) < 2
        }, object: nil)
        let result = XCTWaiter.wait(for: [moved], timeout: 5)
        if result != .completed {
            let details = XCTAttachment(string: "Node \(element.identifier) before=\(before) after=\(element.frame) requested dx=\(dx), pointer \(start) → \(end)")
            details.name = "Page diagram node displacement"
            details.lifetime = .keepAlways
            add(details)
            capture("Page diagram node did not reach its requested position", in: app)
        }
        XCTAssertEqual(result, .completed, "Move the actual page diagram node by the requested screen distance")
        XCTAssertEqual(app.buttons["editor-undo"].label, "Undo Move")
    }

    func performDiagramPointerDrag(from start: CGPoint, to end: CGPoint, in app: XCUIApplication) throws {
        let window = interactionWindow(in: app)
        let frame = window.frame
        XCTAssertTrue(frame.insetBy(dx: 2, dy: 2).contains(start) && frame.insetBy(dx: 2, dy: 2).contains(end),
                      "The entire node drag must stay in the visible window")
        // Both coordinates use the stationary window, never the moving object.
        // A straight pointer drag needs only XCTest's public gesture API.
        let origin = window.coordinate(withNormalizedOffset: .zero)
        let first = origin.withOffset(CGVector(dx: start.x - frame.minX, dy: start.y - frame.minY))
        let last = origin.withOffset(CGVector(dx: end.x - frame.minX, dy: end.y - frame.minY))
        XCTContext.runActivity(named: "Public coordinate drag for the actual diagram object") { activity in
            let input = XCTAttachment(string: "Window \(frame); screen pointer \(start) → \(end); press 0.05 s, velocity 90, terminal hold 0.05 s")
            input.name = "Exact public diagram drag window and endpoints"
            input.lifetime = .keepAlways
            activity.add(input)
            first.press(forDuration: 0.05, thenDragTo: last, withVelocity: 90, thenHoldForDuration: 0.05)
        }
    }

    func expectPageDiagramEndpoints(_ arrow: XCUIElement, source: XCUIElement, destination: XCUIElement) {
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            let start = CGPoint(x: source.frame.maxX, y: source.frame.midY)
            let end = CGPoint(x: destination.frame.minX, y: destination.frame.midY)
            return start.x < end.x && abs(start.y - end.y) <= 3
                && abs(arrow.frame.minX - start.x) <= 3 && abs(arrow.frame.maxX - end.x) <= 3
                && abs(arrow.frame.midY - (start.y + end.y) / 2) <= 3
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 5), .completed,
                       "The actual connector must follow this page's source and destination edges")
    }

    func pageDiagramFrame(_ element: XCUIElement, page: Int, in app: XCUIApplication) -> CGRect {
        let paper = app.images["page-surface-\(page)"].frame
        XCTAssertGreaterThan(paper.width, 0); XCTAssertGreaterThan(paper.height, 0)
        let frame = element.frame
        return CGRect(x: (frame.minX - paper.minX) / paper.width, y: (frame.minY - paper.minY) / paper.height,
                      width: frame.width / paper.width, height: frame.height / paper.height)
    }

    func expectPageDiagramFrame(_ element: XCUIElement, equals expected: CGRect, page: Int, in app: XCUIApplication) {
        let actual = pageDiagramFrame(element, page: page, in: app)
        XCTAssertEqual(actual.minX, expected.minX, accuracy: 0.004)
        XCTAssertEqual(actual.minY, expected.minY, accuracy: 0.004)
        XCTAssertEqual(actual.width, expected.width, accuracy: 0.004)
        XCTAssertEqual(actual.height, expected.height, accuracy: 0.004)
    }
}
