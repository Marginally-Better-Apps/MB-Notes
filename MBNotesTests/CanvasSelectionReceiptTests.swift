import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct CanvasSelectionReceiptTests {
    @Test func durableBoardReceiptPreservesRecoloredDuplicatedSelectionThroughMoveDeleteAndRestart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("selection-receipt-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: url) }
        var manifest = NoteManifest(title: "Receipt", kind: .whiteboard, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        manifest.whiteboard = WhiteboardSpec()
        let package = try NotePackage.create(at: url, manifest: manifest)
        let model = try WhiteboardModel(package: package)
        defer { model.close() }
        try model.commit(PKDrawing(strokes: [stroke(y: 40), stroke(y: 90)]), relativeTo: .zero, replacing: [])
        let host = ReceiptBoardHost(model: model)
        let coordinator = CanvasSelectionCoordinator(host: host)
        coordinator.perform(.activateLasso(rectangle: true))
        coordinator.select([CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0), CGPoint(x: 200, y: 130), CGPoint(x: 0, y: 130)])
        #expect(model.selectionTools.selectedStrokeCount == 2)
        coordinator.perform(.recolor("#4C3AD6"))
        let submitted = try #require(host.submitted), recolored = try #require(host.selectionSnapshot()).drawing
        #expect(!InkContentEquality.equal(submitted, recolored), "Actual native persistence must exercise float32 RGBA normalization")
        #expect(color(submitted.strokes[0]) != color(recolored.strokes[0]))
        #expect(model.selectionTools.selectedStrokeCount == 2)
        coordinator.perform(.duplicate)
        #expect(try #require(host.selectionSnapshot()).drawing.strokes.count == 4)
        #expect(model.selectionTools.selectedStrokeCount == 2)
        coordinator.perform(.move(CGPoint(x: 20, y: 0)))
        let moved = try #require(host.selectionSnapshot()).drawing
        #expect(moved.strokes.count == 4)
        for original in recolored.strokes {
            #expect(moved.strokes.contains { InkContentEquality.equal($0, original) })
        }
        let copies = moved.strokes.filter { $0.path.creationDate > recolored.strokes.map(\.path.creationDate).max()! }
        #expect(copies.count == 2)
        #expect(copies.map(firstPoint) == recolored.strokes.map { CGPoint(x: firstPoint($0).x + 40, y: firstPoint($0).y + 20) })
        coordinator.perform(.delete)
        #expect(try InkContentEquality.equal(#require(host.selectionSnapshot()).drawing, recolored))
        model.undo()
        #expect(try InkContentEquality.equal(#require(host.selectionSnapshot()).drawing, moved))
        model.redo()
        #expect(try InkContentEquality.equal(#require(host.selectionSnapshot()).drawing, recolored))
        model.save(); model.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        let saved = try reopened.drawing(for: Set(reopened.spec.chunks.map(\.id)), relativeTo: .zero)
        #expect(InkContentEquality.equal(saved, recolored))
    }

    @Test func receiptUsesUniqueKeysForReorderedIdenticalTwinsAndRejectsStaleDrawingsRevisionOrOrigin() throws {
        let twin = stroke(y: 40), proposed = PKDrawing(strokes: [twin, twin])
        let source = UUID(), keys = [0, 1].map { WhiteboardPainterOrder(generation: 2, source: source, index: $0) }
        let published = PKDrawing(strokes: [twin, twin])
        let receipt = try #require(CanvasSelectionStrokeMapping.Publication(proposed: proposed, proposedOrders: keys,
            published: published, publishedOrders: keys.reversed(), storageRevision: 7, origin: .zero))
        #expect(receipt.indices(from: proposed, to: published, selected: [1], storageRevision: 7, origin: .zero) == [0])
        #expect(receipt.indices(from: proposed, to: published, selected: [0, 1], storageRevision: 7, origin: .zero) == [0, 1])
        #expect(receipt.indices(from: proposed, to: published, selected: [1], storageRevision: 8, origin: .zero) == nil)
        #expect(receipt.indices(from: proposed, to: published, selected: [1], storageRevision: 7, origin: CGPoint(x: 1, y: 0)) == nil)
        var changed = twin; changed.transform.tx += 0.000_001
        let external = PKDrawing(strokes: [twin, changed])
        #expect(receipt.indices(from: external, to: published, selected: [1], storageRevision: 7, origin: .zero) == nil)
        #expect(receipt.indices(from: proposed, to: external, selected: [1], storageRevision: 7, origin: .zero) == nil)
    }

    @Test func receiptRejectsAmbiguousKeysAndMissingSelectedPublication() throws {
        let twin = stroke(y: 40), proposed = PKDrawing(strokes: [twin, twin])
        let source = UUID(), keys = [0, 1].map { WhiteboardPainterOrder(generation: 2, source: source, index: $0) }
        #expect(CanvasSelectionStrokeMapping.Publication(proposed: proposed, proposedOrders: [keys[0], keys[0]],
            published: proposed, publishedOrders: keys, storageRevision: 7, origin: .zero) == nil)
        #expect(CanvasSelectionStrokeMapping.Publication(proposed: proposed, proposedOrders: keys,
            published: proposed, publishedOrders: [keys[1], keys[1]], storageRevision: 7, origin: .zero) == nil)
        let smaller = PKDrawing(strokes: [twin])
        let receipt = try #require(CanvasSelectionStrokeMapping.Publication(proposed: proposed, proposedOrders: keys,
            published: smaller, publishedOrders: [keys[0]], storageRevision: 7, origin: .zero))
        #expect(receipt.indices(from: proposed, to: smaller, selected: [1], storageRevision: 7, origin: .zero) == nil)
        #expect(receipt.indices(from: proposed, to: smaller, selected: [0], storageRevision: 7, origin: .zero) == [0])
    }

    private func stroke(y: CGFloat) -> PKStroke {
        let points = (0...12).map { index -> PKStrokePoint in
            PKStrokePoint(location: CGPoint(x: 20.25 + CGFloat(index) * 7.125, y: y + 0.25), timeOffset: Double(index) * 0.01,
                size: CGSize(width: 3.25, height: 3.5), opacity: 0.75, force: CGFloat(index + 1) / 16,
                azimuth: 0.25, altitude: 1.25)
        }
        let mask = UIBezierPath(rect: CGRect(x: 15, y: y - 5, width: 65, height: 10))
        return PKStroke(ink: PKInk(.pen, color: UIColor(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255, alpha: 1)),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(y))),
            transform: CGAffineTransform(translationX: 0.125, y: 0.25), mask: mask)
    }
    private func firstPoint(_ stroke: PKStroke) -> CGPoint { stroke.path.first!.location.applying(stroke.transform) }
    private func color(_ stroke: PKStroke) -> [CGFloat] {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #expect(stroke.ink.color.getRed(&r, green: &g, blue: &b, alpha: &a))
        return [r, g, b, a]
    }
}

/// Uses actual durable chunk writes and their assigned painter-order receipt.
@MainActor private final class ReceiptBoardHost: CanvasSelectionHost {
    let model: WhiteboardModel
    var submitted: PKDrawing?
    private var publication: CanvasSelectionStrokeMapping.Publication?
    var selectionTools: CanvasSelectionTools { model.selectionTools }
    var selectionPackage: NotePackage { model.package }
    var selectionManifest: NoteManifest { model.manifest }
    var selectionCatalog: PackCatalog { model.catalog }
    init(model: WhiteboardModel) { self.model = model }
    func selectionSnapshot() -> CanvasEditingSnapshot? {
        do {
            return CanvasEditingSnapshot(pageID: model.manifest.id,
                drawing: try model.drawing(for: Set(model.spec.chunks.map(\.id)), relativeTo: .zero), elements: model.spec.elements)
        } catch { Issue.record("Unexpected receipt read failure: \(error)"); return nil }
    }
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        publication = nil
        do {
            let orders = try model.commit(snapshot.drawing, relativeTo: .zero, replacing: Set(model.spec.chunks.map(\.id)), elements: snapshot.elements)
            let saved = try model.orderedStrokes(for: Set(model.spec.chunks.map(\.id)), relativeTo: .zero)
            submitted = snapshot.drawing
            publication = CanvasSelectionStrokeMapping.Publication(proposed: snapshot.drawing, proposedOrders: orders,
                published: PKDrawing(strokes: saved.map(\.stroke)), publishedOrders: saved.map(\.order),
                storageRevision: try #require(model.storageRevision), origin: .zero)
            return true
        } catch { Issue.record("Unexpected receipt commit failure: \(error)"); return false }
    }
    func publishedSelectionIndices(from proposed: PKDrawing, to published: PKDrawing, selected: Set<Int>) -> Set<Int>? {
        publication?.indices(from: proposed, to: published, selected: selected, storageRevision: model.storageRevision, origin: .zero)
    }
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {}
    func selectionInsertionPoint() -> CGPoint { CGPoint(x: 100, y: 100) }
    func selectionFailed(_ message: String) { Issue.record("Unexpected selection failure: \(message)") }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? { nil }
}
