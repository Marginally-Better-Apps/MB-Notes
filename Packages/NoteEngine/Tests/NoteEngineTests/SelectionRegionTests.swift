import CoreGraphics
import Testing
@testable import NoteEngine

@Suite struct SelectionRegionTests {
    @Test func concaveSelectionDoesNotSelectItsEmptyNotch() throws {
        let region = try #require(SelectionRegion(polygon: [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0),
            CGPoint(x: 100, y: 30), CGPoint(x: 30, y: 30), CGPoint(x: 30, y: 100), CGPoint(x: 0, y: 100)]))
        #expect(region.contains(CGPoint(x: 10, y: 80)))
        #expect(region.contains(CGPoint(x: 80, y: 10)))
        #expect(!region.contains(CGPoint(x: 60, y: 60)))
        #expect(!region.intersects(polyline: [CGPoint(x: 50, y: 50), CGPoint(x: 90, y: 90)]))
        #expect(region.intersects(polyline: [CGPoint(x: -20, y: 20), CGPoint(x: 120, y: 20)]))
    }

    @Test func boundariesDotsAndNegativeWorldCoordinatesAreIncluded() throws {
        let region = try #require(SelectionRegion(rectangle: CGRect(x: -10_000_000, y: -80, width: 100, height: 50)))
        #expect(region.contains(CGPoint(x: -9_999_900, y: -30)))
        #expect(region.intersects(polyline: [CGPoint(x: -9_999_999, y: -81)], tolerance: 1))
        #expect(!region.intersects(polyline: [CGPoint(x: -9_999_999, y: -82)], tolerance: 1))
        #expect(region.intersects(polyline: [CGPoint(x: -10_000_010, y: -80), CGPoint(x: -9_999_900, y: -80)]))
        let far = try #require(SelectionRegion(rectangle: CGRect(x: -1e12, y: 1e12, width: 100, height: 50)))
        #expect(far.contains(CGPoint(x: -1e12 + 50, y: 1e12 + 25)), "area calculation must not cancel at distant world origins")
    }

    @Test func rotatedElementUsesItsActualCornersAndEnclosingSelections() throws {
        let element = PageElement.text("Rotated", frame: Rect(x: 0, y: 0, width: 100, height: 20))
        var rotated = element; rotated.rotation = .pi / 2
        let bounds = SelectionRegion.bounds(of: rotated)
        #expect(abs(bounds.minX - 40) < 0.0001 && abs(bounds.minY + 40) < 0.0001)
        #expect(abs(bounds.width - 20) < 0.0001 && abs(bounds.height - 100) < 0.0001)
        let tip = try #require(SelectionRegion(rectangle: CGRect(x: 45, y: -39, width: 5, height: 5)))
        let oldCorner = try #require(SelectionRegion(rectangle: CGRect(x: 0, y: 0, width: 5, height: 5)))
        #expect(tip.intersects(rotated))
        #expect(!oldCorner.intersects(rotated))
        // Region is wholly inside the object; no object corner falls in the region.
        let middle = try #require(SelectionRegion(rectangle: CGRect(x: 45, y: 0, width: 5, height: 5)))
        #expect(middle.intersects(rotated))
    }

    @Test func degenerateInputsAreRejectedWithoutInventingSelections() throws {
        #expect(SelectionRegion(polygon: []) == nil)
        #expect(SelectionRegion(polygon: [.zero, .zero, .zero]) == nil)
        #expect(SelectionRegion(polygon: [.zero, CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 2)]) == nil)
        #expect(SelectionRegion(polygon: [.zero, CGPoint(x: CGFloat.infinity, y: 0), CGPoint(x: 2, y: 2)]) == nil)
        #expect(SelectionRegion(rectangle: .null) == nil)
        #expect(SelectionRegion(rectangle: CGRect(x: 0, y: 0, width: 0, height: 20)) == nil)
        #expect(SelectionRegion(rectangle: CGRect(x: 0, y: 0, width: -20, height: 20)) == nil)
        let region = try #require(SelectionRegion(rectangle: CGRect(x: 0, y: 0, width: 20, height: 20)))
        #expect(!region.intersects(polyline: []))
        #expect(!region.intersects(polyline: [CGPoint(x: CGFloat.nan, y: 0)]))
        #expect(!region.intersects(polyline: [.zero], tolerance: -1))
        var invalid = PageElement.text("Invalid", frame: Rect(x: 0, y: 0, width: 20, height: 20))
        invalid.rotation = .nan
        #expect(!region.intersects(invalid))
    }
}
