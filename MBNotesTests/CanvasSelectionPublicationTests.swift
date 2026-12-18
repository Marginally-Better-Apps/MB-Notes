import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct CanvasSelectionPublicationTests {
    @Test func synchronousViewReloadDuringCommitPreservesMixedSelectionForNextMove() throws {
        let host = try host()
        defer { try? FileManager.default.removeItem(at: host.selectionPackage.url) }
        let coordinator = CanvasSelectionCoordinator(host: host)
        host.didPublish = { coordinator.update() }
        select(coordinator)
        coordinator.perform(.recolor("#4C3AD6"))
        #expect(host.commits == 1)
        #expect(host.selectionTools.selectedStrokeCount == 1)
        #expect(host.selectionTools.selectedElementCount == 1)
        #expect(coordinator.overlay.accessibilityValue == "1 strokes, 1 objects")
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        #expect(host.commits == 2)
        let stroke = try #require(host.current.drawing.strokes.first)
        let point = try #require(stroke.path.first)
        #expect(point.location.applying(stroke.transform) == CGPoint(x: 40, y: 40))
        #expect(host.current.elements.first?.frame.x == 60)
        #expect(host.selectionTools.selectedStrokeCount == 1 && host.selectionTools.selectedElementCount == 1)
        coordinator.perform(.delete)
        #expect(host.commits == 3)
        #expect(host.current.drawing.strokes.isEmpty && host.current.elements.isEmpty)
    }

    @Test func explicitStopDuringPublicationDoesNotResurrectSelection() throws {
        let host = try host()
        defer { try? FileManager.default.removeItem(at: host.selectionPackage.url) }
        let coordinator = CanvasSelectionCoordinator(host: host)
        host.didPublish = { coordinator.stop(); coordinator.update() }
        select(coordinator)
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        #expect(host.commits == 1)
        #expect(!host.selectionTools.isActive && !host.selectionTools.hasSelection)
        #expect(coordinator.overlay.selectionBounds.isNull)
        #expect(coordinator.overlay.accessibilityValue == "0 strokes, 0 objects")
    }

    @Test func laterExternalInkChangeStillClearsExactSelectionAndAccessibilityCount() throws {
        let host = try host()
        defer { try? FileManager.default.removeItem(at: host.selectionPackage.url) }
        let coordinator = CanvasSelectionCoordinator(host: host)
        host.didPublish = { coordinator.update() }
        select(coordinator)
        coordinator.perform(.recolor("#4C3AD6"))
        var changed = try #require(host.current.drawing.strokes.first)
        changed.transform.tx += 0.000_001
        host.current = CanvasEditingSnapshot(pageID: host.current.pageID, drawing: PKDrawing(strokes: [changed]),
                                             elements: host.current.elements)
        coordinator.update()
        #expect(!host.selectionTools.hasSelection)
        #expect(coordinator.overlay.accessibilityValue == "0 strokes, 0 objects")
        coordinator.perform(.delete)
        #expect(host.commits == 1, "A post-publication external edit must still reject stale selection indices")
        #expect(InkContentEquality.equal(host.current.drawing.strokes[0], changed))
    }

    private func select(_ coordinator: CanvasSelectionCoordinator) {
        coordinator.perform(.activateLasso(rectangle: true))
        coordinator.select([CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 120), CGPoint(x: 0, y: 120)])
    }

    private func host() throws -> ReentrantSelectionHost {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("selection-publication-\(UUID().uuidString).mbnote")
        let manifest = NoteFactory.note(title: "Publication", accentColor: "#4C3AD6",
            paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty)
        let package = try NotePackage.create(at: url, manifest: manifest)
        let points = [CGPoint(x: 20, y: 40), CGPoint(x: 100, y: 40)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1, size: CGSize(width: 3, height: 3),
                          opacity: 1, force: 0.5, azimuth: 0.2, altitude: 1.2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))
        let element = PageElement(kind: .text, frame: Rect(x: 40, y: 50, width: 80, height: 30), text: TextContent(string: "Text"))
        return ReentrantSelectionHost(package: package, manifest: manifest,
            current: CanvasEditingSnapshot(pageID: try #require(manifest.pages.first?.id), drawing: PKDrawing(strokes: [stroke]), elements: [element]))
    }
}

/// Reproduces the synchronous update invoked by a controller's view reload
/// between host publication and the coordinator's authoritative readback.
@MainActor private final class ReentrantSelectionHost: CanvasSelectionHost {
    let selectionTools = CanvasSelectionTools()
    let selectionPackage: NotePackage
    let selectionManifest: NoteManifest
    var selectionCatalog: PackCatalog { .empty }
    var current: CanvasEditingSnapshot
    var commits = 0
    var didPublish: (() -> Void)?

    init(package: NotePackage, manifest: NoteManifest, current: CanvasEditingSnapshot) {
        selectionPackage = package; selectionManifest = manifest; self.current = current
    }
    func selectionSnapshot() -> CanvasEditingSnapshot? {
        CanvasEditingSnapshot(pageID: current.pageID, drawing: PKDrawing(strokes: current.drawing.strokes), elements: current.elements)
    }
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        current = snapshot; commits += 1; didPublish?(); return true
    }
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {}
    func selectionInsertionPoint() -> CGPoint { CGPoint(x: 100, y: 100) }
    func selectionFailed(_ message: String) { Issue.record("Unexpected selection failure: \(message)") }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? { nil }
}
