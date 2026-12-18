import Testing
import UIKit
@testable import MBNotes

@Suite struct CanvasViewportGeometryTests {
    @Test func resizedHostDoesNotReserveAKeyboardAlreadyOutsideItsBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 844, height: 180)
        let keyboardBeforeHostResize = CGRect(x: 0, y: 180, width: 844, height: 215)
        let strip = CGRect(x: 0, y: 132, width: 844, height: 48)
        let obstruction = CanvasViewportGeometry.bottomObstruction(bounds: bounds,
            keyboard: keyboardBeforeHostResize, formatStrip: strip, safeBottom: 0)
        #expect(obstruction == 48)
        #expect(bounds.height - obstruction == 132, "the visible paper must not collapse after host keyboard avoidance")
    }

    @Test func fullCanvasReservesTheKeyboardAndFormatStripOnce() {
        let bounds = CGRect(x: 0, y: 0, width: 844, height: 390)
        let keyboard = CGRect(x: 0, y: 195, width: 844, height: 195)
        let strip = CGRect(x: 0, y: 147, width: 844, height: 48)
        let obstruction = CanvasViewportGeometry.bottomObstruction(bounds: bounds,
            keyboard: keyboard, formatStrip: strip, safeBottom: 21)
        #expect(obstruction == 243)
        #expect(bounds.height - obstruction == strip.minY)
    }

    @Test func endingTypingRestoresTheSafeAreaWithoutKeepingTheOldStripReservation() {
        let bounds = CGRect(x: 0, y: 0, width: 844, height: 390)
        let safeAreaGuide = CGRect(x: 0, y: 369, width: 844, height: 21)
        let obstruction = CanvasViewportGeometry.bottomObstruction(bounds: bounds,
            keyboard: safeAreaGuide, formatStrip: nil, safeBottom: 21)
        #expect(obstruction == 21)
    }

    @Test func caretPaddingFitsTheRemainingLandscapeTypingArea() {
        let caret = CGRect(x: 200, y: 350, width: 2, height: 20)
        let target = CanvasViewportGeometry.caretTarget(caret, viewport: CGSize(width: 844, height: 390),
            insets: UIEdgeInsets(top: 90, left: 0, bottom: 230, right: 0), padding: CGSize(width: 40, height: 60))
        #expect(target.height <= 70)
        #expect(target.contains(caret))
        #expect(target.minY < caret.minY && target.maxY > caret.maxY)
    }
}
