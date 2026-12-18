import CoreGraphics
import Testing
@testable import NoteEngine

@Suite struct EditingGestureClassifierTests {
    private func walk(_ vertices: [CGPoint], samples: Int = 8) -> [CGPoint] {
        zip(vertices, vertices.dropFirst()).flatMap { a, b in
            (0..<samples).map { i in
                let t = CGFloat(i) / CGFloat(samples)
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
        } + Array(vertices.suffix(1))
    }

    @Test func deliberateDenseScratchRequiresRepeatedWideTraversals() {
        let vertices = (0...8).map { i in CGPoint(x: i.isMultiple(of: 2) ? -180 : 0, y: -100 + CGFloat(i) * 5) }
        let scratch = walk(vertices)
        #expect(EditingGestureClassifier.isScratchOut(scratch))
        #expect(EditingGestureClassifier.isScratchOut(scratch.map { CGPoint(x: $0.y, y: $0.x) }))
        #expect(!EditingGestureClassifier.isScratchOut(walk(Array(vertices.prefix(4)))))
        #expect(EditingGestureClassifier.closedLoop(scratch) == nil)
    }

    @Test func ordinaryHandwritingDoesNotBecomeAScratchOrSelectionLoop() {
        // Repeated cursive humps turn locally, rather than crossing the full word width.
        let cursive = (0...120).map { i in CGPoint(x: CGFloat(i) * 2, y: 30 + sin(CGFloat(i) * .pi / 10) * 15) }
        #expect(!EditingGestureClassifier.isScratchOut(cursive))
        #expect(EditingGestureClassifier.closedLoop(cursive) == nil)
        let smallO = (0...64).map { i in CGPoint(x: 15 + cos(CGFloat(i) * .pi / 32) * 12,
                                               y: 30 + sin(CGFloat(i) * .pi / 32) * 18) }
        #expect(!EditingGestureClassifier.isScratchOut(smallO))
        #expect(EditingGestureClassifier.closedLoop(smallO) == nil)
        let printedW = walk([CGPoint(x: 0, y: 0), CGPoint(x: 20, y: 60), CGPoint(x: 40, y: 10),
                             CGPoint(x: 60, y: 60), CGPoint(x: 80, y: 0)])
        #expect(!EditingGestureClassifier.isScratchOut(printedW))
    }

    @Test func largeClosedLoopReturnsItsActualRegion() throws {
        let loop = (0...80).map { i in CGPoint(x: -500 + cos(CGFloat(i) * .pi / 40) * 90,
                                             y: 900 + sin(CGFloat(i) * .pi / 40) * 60) }
        let region = try #require(EditingGestureClassifier.closedLoop(loop))
        #expect(region.contains(CGPoint(x: -500, y: 900)))
        #expect(!region.contains(CGPoint(x: -405, y: 900)))
        #expect(EditingGestureClassifier.closedLoop(Array(loop.dropLast(10))) == nil)
    }

    @Test func invalidAndDegenerateGesturesAreHarmless() {
        for points in [[], [.zero], Array(repeating: CGPoint.zero, count: 100),
                       [CGPoint(x: CGFloat.infinity, y: 0), .zero], [CGPoint(x: 0, y: CGFloat.nan), .zero]] {
            #expect(!EditingGestureClassifier.isScratchOut(points))
            #expect(EditingGestureClassifier.closedLoop(points) == nil)
        }
    }
}
