import CoreGraphics
import Foundation
import Testing
@testable import NoteEngine

@Suite struct ShapeConnectionTests {
    @Test func connectorTracksBothTargetsAfterMoveResizeAndRotation() throws {
        var first = PageElement(kind: .shape, frame: Rect(x: 20, y: 40, width: 100, height: 60), shape: ShapeContent())
        var second = PageElement(kind: .shape, frame: Rect(x: 300, y: 40, width: 100, height: 60), shape: ShapeContent())
        let connector = PageElement(kind: .shape, frame: Rect(x: 120, y: 50, width: 180, height: 40),
            shape: ShapeContent(type: .arrow, lineWidth: 2,
                startAttachment: ShapeAttachment(elementID: first.id, x: 1, y: 0.5),
                endAttachment: ShapeAttachment(elementID: second.id, x: 0, y: 0.5)))
        let resolved = ShapeGeometry.resolvingConnections(in: [first, second, connector])[2]
        assertEndpoints(resolved, start: CGPoint(x: 120, y: 70), end: CGPoint(x: 300, y: 70))
        first.frame.width = 200
        second.frame.y = 150
        second.rotation = .pi / 2
        let moved = ShapeGeometry.resolvingConnections(in: [first, second, resolved])[2]
        assertEndpoints(moved, start: CGPoint(x: 220, y: 70), end: CGPoint(x: 350, y: 130))
        #expect(moved.shape?.startAttachment?.elementID == first.id)
        #expect(moved.shape?.endAttachment?.elementID == second.id)
    }

    @Test func resolvingAgainIsIdempotentAndIndependentOfArrayOrder() {
        let target = PageElement(kind: .shape, frame: Rect(x: 300, y: 200, width: 100, height: 100), shape: ShapeContent())
        let connector = PageElement(kind: .shape, frame: Rect(x: 0, y: 0, width: 100, height: 30),
            shape: ShapeContent(type: .line, endAttachment: ShapeAttachment(elementID: target.id, x: 0, y: 0.5)))
        let once = ShapeGeometry.resolvingConnections(in: [connector, target])
        let twice = ShapeGeometry.resolvingConnections(in: once)
        #expect(abs(once[0].frame.x - twice[0].frame.x) < 0.0001)
        #expect(abs(once[0].frame.width - twice[0].frame.width) < 0.0001)
        let reversed = ShapeGeometry.resolvingConnections(in: [target, connector])
        #expect(once[0] == reversed[1])
    }

    @Test func missingTargetsDetachAndKeepTheLastEndpoint() {
        let connector = PageElement(kind: .shape, frame: Rect(x: 10, y: 20, width: 100, height: 30),
            shape: ShapeContent(type: .arrow, endAttachment: ShapeAttachment(elementID: UUID(), x: 0, y: 0.5)))
        let resolved = ShapeGeometry.resolvingConnections(in: [connector])[0]
        #expect(resolved.shape?.endAttachment == nil)
        assertEndpoints(resolved, start: CGPoint(x: 11, y: 35), end: CGPoint(x: 109, y: 35))
    }

    @Test func unrelatedAndClosedShapesKeepTheirGeometry() {
        let element = PageElement(kind: .shape, frame: Rect(x: 10, y: 20, width: 100, height: 30),
            shape: ShapeContent(type: .rectangle, endAttachment: ShapeAttachment(elementID: UUID(), x: 0, y: 0.5)))
        #expect(ShapeGeometry.resolvingConnections(in: [element]) == [element])
    }

    private func assertEndpoints(_ element: PageElement, start: CGPoint, end: CGPoint) {
        let center = CGPoint(x: element.frame.x + element.frame.width / 2, y: element.frame.y + element.frame.height / 2)
        let half = (element.frame.width - (element.shape?.lineWidth ?? 2)) / 2
        let actualStart = CGPoint(x: center.x - cos(element.rotation) * half, y: center.y - sin(element.rotation) * half)
        let actualEnd = CGPoint(x: center.x + cos(element.rotation) * half, y: center.y + sin(element.rotation) * half)
        #expect(abs(actualStart.x - start.x) < 0.001 && abs(actualStart.y - start.y) < 0.001)
        #expect(abs(actualEnd.x - end.x) < 0.001 && abs(actualEnd.y - end.y) < 0.001)
    }
}
