import XCTest
import UIKit

/// Reveals real popup rows before one ordinary native activation.
extension UIInteractionTestCase {
    func tapSelectionMenuRow(_ identifier: String, prefix: String, in app: XCUIApplication) {
        let item = app.buttons[identifier].firstMatch
        for _ in 0..<6 {
            var visible = interactionWindow(in: app).frame.insetBy(dx: 2, dy: 2)
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists && keyboard.isHittable && keyboard.frame.intersects(visible) {
                visible.size.height = max(0, keyboard.frame.minY - visible.minY - 4)
            }
            // A freshly expanded native submenu can omit its last rows from the
            // first AX snapshot. Wait for a complete real row before scrolling.
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard item.exists else { return false }
                let frame = item.frame
                // UIKit can publish a menu row before its activation point.
                // Asking hittability for that zero/offscreen frame throws.
                return !frame.isEmpty && visible.contains(frame) && item.isEnabled && item.isHittable
            }, object: nil)
            if XCTWaiter.wait(for: [ready], timeout: 2) == .completed {
                item.tap()
                return
            }
            // UIKit can expose a SwiftUI popup as a generic container rather
            // than a table. Identify its actual command descendants and bounds.
            let owners = [app.menus, app.collectionViews, app.tables, app.scrollViews, app.otherElements]
            // Use a visible command from the main menu or either submenu.
            // Selection Options can itself be virtualized below the fold.
            let anchors = ["selection-copy", "selection-options", "selection-violet", "selection-larger"]
            let containers = owners.flatMap { owner in
                anchors.flatMap { owner.containing(.button, identifier: prefix + $0).allElementsBoundByIndex }
            }
            let frames = containers.compactMap { container -> CGRect? in
                guard !["note-canvas", "whiteboard-canvas"].contains(container.identifier),
                      !container.scrollViews["note-canvas"].exists,
                      !container.scrollViews["whiteboard-canvas"].exists,
                      container.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ OR identifier BEGINSWITH %@",
                        prefix + "selection-", prefix + "lasso-")).count >= 2 else { return nil }
                let frame = container.frame.intersection(visible)
                return !frame.isNull && frame.width > 80 && frame.height > 48 ? frame : nil
            }
            guard let frame = frames.min(by: { $0.width * $0.height < $1.width * $1.height }) else {
                let hierarchy = XCTAttachment(string: app.debugDescription)
                hierarchy.name = "Selection popup command hierarchy"
                hierarchy.lifetime = .keepAlways
                XCTContext.runActivity(named: "Locate the native selection popup") { $0.add(hierarchy) }
                XCTFail("Find the actual selection popup containing its commands before scrolling to \(identifier)")
                return
            }
            let region = frame.insetBy(dx: 8, dy: 6)
            let towardTop = item.exists && !item.frame.isEmpty && item.frame.minY < region.minY
            let from = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.25 : 0.75))
            let to = CGPoint(x: region.midX, y: region.minY + region.height * (towardTop ? 0.75 : 0.25))
            let window = interactionWindow(in: app)
            let origin = window.coordinate(withNormalizedOffset: .zero)
            let start = origin.withOffset(CGVector(dx: from.x - window.frame.minX, dy: from.y - window.frame.minY))
            let end = origin.withOffset(CGVector(dx: to.x - window.frame.minX, dy: to.y - window.frame.minY))
            start.press(forDuration: 0.05, thenDragTo: end,
                withVelocity: 200, thenHoldForDuration: 0.05)
        }
        XCTFail("Scroll the actual selection popup until the complete \(identifier) row is visible, enabled and tappable")
    }

}
