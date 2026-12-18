import NoteEngine
import Observation
import PencilKit
import Testing
import UIKit
@testable import MBNotes

private final class ObservationNotifications: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func record() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@MainActor
@Suite struct WhiteboardUpdateTests {
    private func model() throws -> WhiteboardModel {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("board-update-\(UUID().uuidString).mbnote")
        let manifest = NoteManifest(title: "Update regression", kind: .whiteboard,
            accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        return try WhiteboardModel(package: NotePackage.create(at: url, manifest: manifest))
    }

    @Test func rememberingAnUnchangedViewportDoesNotPublishOrWriteHistory() throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let changes = ObservationNotifications()
        withObservationTracking { _ = model.spec } onChange: { changes.record() }
        model.rememberViewport(center: model.spec.center.cgPoint, zoom: model.spec.zoom)
        #expect(changes.value == 0)
        #expect(try model.package.readWhiteboardUndo() == nil)
    }

    @Test func aChangedViewportStillPersistsItsExactCenterAndZoom() throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        model.rememberViewport(center: CGPoint(x: 120.5, y: -840.25), zoom: 1.5)
        let journal = try #require(try model.package.readWhiteboardUndo())
        #expect(journal.center == CanvasPoint(x: 120.5, y: -840.25))
        #expect(journal.zoom == 1.5)
    }

    @Test func attachingTheUIKitControllerDoesNotInvalidateTheObservedModel() throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let changes = ObservationNotifications()
        withObservationTracking { _ = model.controller } onChange: { changes.record() }
        let controller = WhiteboardCanvasController(model: model)
        #expect(model.controller === controller)
        #expect(changes.value == 0)
    }

    @Test func requestedModeWaitsUntilTheSwiftUIUpdateReturns() async throws {
        let model = try model()
        defer { model.close(); try? FileManager.default.removeItem(at: model.package.url) }
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        #expect(!controller.canvas.drawingGestureRecognizer.isEnabled)
        model.mode = .pen
        let configuration = WhiteboardCanvasConfiguration(mode: model.mode,
            fingerDrawing: model.fingerDrawing, revision: model.revision, selection: model.selection)
        controller.requestApply(configuration)
        #expect(!controller.canvas.drawingGestureRecognizer.isEnabled,
            "becoming first responder must happen after the representable update")
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        #expect(controller.canvas.drawingGestureRecognizer.isEnabled)
        #expect(model.mode == .pen)
        let spec = model.spec
        controller.requestApply(configuration)
        controller.apply()
        #expect(model.spec == spec, "applying an unchanged mode must leave document state untouched")
    }

    @Test func equalTimeOverlappingChunkInkKeepsNativeOrderPixelsAndSelectionAcrossEquivalentSets() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-order-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let ids = [1, 2, 3].map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }
        func stroke(_ color: UIColor, origin: CanvasPoint, time: Date) -> PKStroke {
            let points = (0...12).map { i in
                PKStrokePoint(location: CGPoint(x: 20 + CGFloat(i) * 10 - origin.x, y: 40 - origin.y),
                    timeOffset: Double(i) * 0.01, size: CGSize(width: 12, height: 12),
                    opacity: 1, force: 1, azimuth: 0.2, altitude: 1.2)
            }
            return PKStroke(ink: PKInk(.pen, color: color),
                path: PKStrokePath(controlPoints: points, creationDate: time))
        }
        let origins = [CanvasPoint(), CanvasPoint(x: 2048), CanvasPoint(y: 2048)]
        let chunks = zip(ids, origins).map { id, origin in
            WhiteboardChunk(id: id, origin: origin, bounds: Rect(x: 14, y: 34, width: 132, height: 12),
                            strokeCount: id == ids[0] ? 2 : 1)
        }
        var manifest = NoteManifest(title: "Equal-time ink", kind: .whiteboard,
            accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        manifest.whiteboard = WhiteboardSpec(chunks: chunks)
        let package = try NotePackage.create(at: root, manifest: manifest)
        let inks = [
            PKDrawing(strokes: [stroke(.yellow, origin: origins[0], time: date), stroke(.red, origin: origins[0], time: date)]),
            PKDrawing(strokes: [stroke(.blue, origin: origins[1], time: date)]),
            PKDrawing(strokes: [stroke(.green, origin: origins[2], time: date.addingTimeInterval(-1))]),
        ]
        for (chunk, ink) in zip(chunks, inks) { try package.writeInk(InkDrawingArchive.data(for: ink), for: chunk.id) }
        let model = try WhiteboardModel(package: package)
        defer { model.close() }
        let viewport = CGRect(x: 0, y: 0, width: 160, height: 80)
        #expect(model.chunks(in: viewport) == Set(ids))
        let sets = (0..<32).map { variant -> Set<UUID> in
            var value = Set<UUID>(minimumCapacity: variant + 3)
            let order = variant.isMultiple(of: 2) ? ids : Array(ids.reversed())
            for id in order { value.insert(id) }
            return value
        }
        let original = try model.drawing(for: sets[0], relativeTo: .zero)
        #expect(original.strokes.count == 4)
        #expect(colors(in: original) == ["#00FF00", "#FFFF00", "#FF0000", "#0000FF"],
                "Chronology precedes tie-breaking; tied strokes retain their stored chunk order")
        let pixel = try centerPixel(in: original, rect: viewport)
        #expect(pixel[2] > pixel[0] && pixel[2] > pixel[1], "The actual final overlapping stroke must render blue")
        let host = OrderedChunkSelectionHost(model: model, sets: sets)
        let selection = CanvasSelectionCoordinator(host: host)
        selection.perform(.activateLasso(rectangle: true))
        selection.select([CGPoint(x: 5, y: 20), CGPoint(x: 155, y: 20), CGPoint(x: 155, y: 60), CGPoint(x: 5, y: 60)])
        #expect(model.selectionTools.selectedStrokeCount == 4)
        for ids in sets {
            let actual = try model.drawing(for: ids, relativeTo: .zero)
            #expect(InkContentEquality.equal(actual, original), "Equivalent chunk sets must yield identical ordered native drawings")
            #expect(try centerPixel(in: actual, rect: viewport) == pixel,
                    "Tied-date chunk iteration must not change visible overlap order")
            selection.update()
            #expect(model.selectionTools.selectedStrokeCount == 4,
                    "Reconstructed live board snapshots must retain valid selected indices")
        }
        selection.perform(.captureElement)
        let copied = try #require(model.selectionTools.capturedElement)
        let copiedDrawing = try copied.validatedDrawing()
        #expect(colors(in: copiedDrawing) == ["#00FF00", "#FFFF00", "#FF0000", "#0000FF"])
        model.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        let restored = try reopened.drawing(for: sets.last!, relativeTo: .zero)
        #expect(colors(in: restored) == colors(in: original))
        #expect(try centerPixel(in: restored, rect: viewport) == pixel)
    }

    @Test func recoloringAndMovingLowerEqualDateInkRetainsActualTopPixelsThroughHistoryAndRestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-paint-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let redID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let blueID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        func stroke(color: UIColor, from: CGFloat, to: CGFloat, origin: CGFloat) -> PKStroke {
            let points = (0...12).map { index in
                PKStrokePoint(location: CGPoint(x: from + (to - from) * CGFloat(index) / 12 - origin, y: 40),
                    timeOffset: Double(index) * 0.01, size: CGSize(width: 12, height: 12),
                    opacity: 1, force: 1, azimuth: 0.2, altitude: 1.2)
            }
            return PKStroke(ink: PKInk(.monoline, color: color),
                path: PKStrokePath(controlPoints: points, creationDate: date), randomSeed: 99)
        }
        let chunks = [WhiteboardChunk(id: redID, origin: CanvasPoint(x: 2048), bounds: Rect(x: 1974, y: 34, width: 212, height: 12), strokeCount: 1),
                      WhiteboardChunk(id: blueID, origin: CanvasPoint(), bounds: Rect(x: 1894, y: 34, width: 232, height: 12), strokeCount: 1)]
        var manifest = NoteManifest(title: "Stable paint order", kind: .whiteboard, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        manifest.whiteboard = WhiteboardSpec(chunks: chunks)
        let package = try NotePackage.create(at: root, manifest: manifest)
        try package.writeInk(InkDrawingArchive.data(for: PKDrawing(strokes: [stroke(color: .red, from: 1980, to: 2180, origin: 2048)])), for: redID)
        try package.writeInk(InkDrawingArchive.data(for: PKDrawing(strokes: [stroke(color: .blue, from: 1900, to: 2120, origin: 0)])), for: blueID)
        let model = try WhiteboardModel(package: package)
        defer { model.close() }
        func current() throws -> PKDrawing { try model.drawing(for: Set(model.spec.chunks.map(\.id)), relativeTo: .zero) }
        let viewport = CGRect(x: 1988, y: 0, width: 120, height: 80)
        let original = try current()
        #expect(colors(in: original) == ["#FF0000", "#0000FF"])
        let top = try centerPixel(in: original, rect: viewport)
        #expect(top[2] > top[0] && top[2] > top[1])
        try model.commit(InkEditing.recoloring(original, indices: [0], colorHex: "#FFFF00"), relativeTo: .zero,
                         replacing: Set(model.spec.chunks.map(\.id)))
        #expect(!model.spec.chunks.contains { $0.id == redID } && model.spec.chunks.contains { $0.id == blueID },
                "This must replace the lower stroke's file while retaining the top stroke's old file")
        let recolored = try current()
        #expect(colors(in: recolored) == ["#FFFF00", "#0000FF"])
        #expect(try centerPixel(in: recolored, rect: viewport) == top, "Recolor must not raise lower ink above its overlapping peer")
        try model.commit(InkEditing.transforming(recolored, indices: [0], by: CGAffineTransform(translationX: 5, y: 0)),
                         relativeTo: .zero, replacing: Set(model.spec.chunks.map(\.id)))
        #expect(colors(in: try current()) == ["#FFFF00", "#0000FF"])
        #expect(try centerPixel(in: current(), rect: viewport) == top)
        model.undo()
        #expect(colors(in: try current()) == ["#FFFF00", "#0000FF"])
        #expect(try centerPixel(in: current(), rect: viewport) == top)
        model.undo()
        #expect(colors(in: try current()) == ["#FF0000", "#0000FF"])
        #expect(try centerPixel(in: current(), rect: viewport) == top)
        model.redo(); model.redo()
        #expect(colors(in: try current()) == ["#FFFF00", "#0000FF"])
        #expect(try centerPixel(in: current(), rect: viewport) == top)
        model.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        func saved() throws -> PKDrawing { try reopened.drawing(for: Set(reopened.spec.chunks.map(\.id)), relativeTo: .zero) }
        #expect(colors(in: try saved()) == ["#FFFF00", "#0000FF"])
        #expect(try centerPixel(in: saved(), rect: viewport) == top)
        reopened.undo(); reopened.undo()
        #expect(colors(in: try saved()) == ["#FF0000", "#0000FF"])
        #expect(try centerPixel(in: saved(), rect: viewport) == top)
        reopened.redo(); reopened.redo()
        #expect(try centerPixel(in: saved(), rect: viewport) == top)
    }

    @Test func appendedInkGenerationIncludesUndoneHistoryAfterReopening() throws {
        let board = try model()
        defer { board.close(); try? FileManager.default.removeItem(at: board.package.url) }
        let points = (0...12).map { index in
            PKStrokePoint(location: CGPoint(x: 20 + index * 8, y: 40), timeOffset: Double(index) * 0.01,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 0.5, azimuth: 0.2, altitude: 1.2)
        }
        let source = PKStroke(ink: PKInk(.pen, color: .red),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)), randomSeed: 77)
        try board.commit(PKDrawing(strokes: [source]), relativeTo: .zero, replacing: [])
        #expect(board.spec.chunks.flatMap { $0.painterOrders ?? [] }.map(\.generation) == [1])
        let current = try board.drawing(for: Set(board.spec.chunks.map(\.id)), relativeTo: .zero)
        var blue = source; blue.ink = PKInk(.pen, color: .blue)
        try board.commit(PKDrawing(strokes: current.strokes + [blue]), relativeTo: .zero,
                         replacing: Set(board.spec.chunks.map(\.id)))
        #expect(board.spec.chunks.flatMap { $0.painterOrders ?? [] }.map(\.generation) == [1, 2])
        board.undo()
        #expect(board.canRedo)
        board.close()
        let reopened = try WhiteboardModel(package: board.package)
        defer { reopened.close() }
        let red = try reopened.drawing(for: Set(reopened.spec.chunks.map(\.id)), relativeTo: .zero)
        var green = source; green.ink = PKInk(.pen, color: .green)
        try reopened.commit(PKDrawing(strokes: red.strokes + [green]), relativeTo: .zero,
                            replacing: Set(reopened.spec.chunks.map(\.id)))
        #expect(reopened.spec.chunks.flatMap { $0.painterOrders ?? [] }.map(\.generation) == [1, 3],
                "The new branch must derive its maximum from retained redo metadata, not only the visible red stroke")
        #expect(!reopened.canRedo)
        #expect(colors(in: try reopened.drawing(for: Set(reopened.spec.chunks.map(\.id)), relativeTo: .zero)) == ["#FF0000", "#00FF00"])
    }

    @Test func mismatchedStoredInkCountThrowsBeforeCachingWithoutRewritingOriginalBytes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-count-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let chunk = WhiteboardChunk(origin: CanvasPoint(), bounds: Rect(x: 0, y: 0, width: 100, height: 100), strokeCount: 1)
        var manifest = NoteManifest(title: "Damaged chunk count", kind: .whiteboard,
            accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper))
        manifest.whiteboard = WhiteboardSpec(chunks: [chunk])
        let package = try NotePackage.create(at: root, manifest: manifest)
        let originalBytes = try InkDrawingArchive.data(for: PKDrawing())
        try package.writeInk(originalBytes, for: chunk.id)
        let board = try WhiteboardModel(package: package)
        defer { board.close() }
        #expect(throws: CocoaError.self) { try board.drawing(for: [chunk.id], relativeTo: .zero) }
        #expect(board.cachedChunkCount == 0)
        #expect(package.readInk(for: chunk.id) == originalBytes)
        #expect(board.spec.chunks == [chunk])
        #expect(try package.readWhiteboardUndo() == nil)
    }

    private func colors(in drawing: PKDrawing) -> [String] {
        drawing.strokes.map { stroke in
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            #expect(stroke.ink.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
            #expect(alpha == 1)
            return ColorSpec.hexString(r: red, g: green, b: blue)
        }
    }

    private func centerPixel(in drawing: PKDrawing, rect: CGRect) throws -> [UInt8] {
        let image = drawing.image(from: rect, scale: 1)
        let cgImage = try #require(image.cgImage)
        var bytes = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        try bytes.withUnsafeMutableBytes { storage in
            let context = try #require(CGContext(data: storage.baseAddress, width: cgImage.width, height: cgImage.height,
                bitsPerComponent: 8, bytesPerRow: cgImage.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        }
        let index = ((cgImage.height / 2) * cgImage.width + cgImage.width / 2) * 4
        return Array(bytes[index..<(index + 4)])
    }

    private func descendants(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    @Test(arguments: [1.0, 0.75])
    func reopenedTextRemainsInTheSavedViewportAndTouchModesStillReachTheirOwners(zoom: Double) throws {
        let original = try model()
        defer { try? FileManager.default.removeItem(at: original.package.url) }
        let element = PageElement.text("Persisted board text", frame: Rect(x: -100, y: -100, width: 220, height: 60))
        original.addElement(element)
        original.rememberViewport(center: CGPoint(x: 10, y: -70), zoom: zoom)
        original.close()
        let reopened = try WhiteboardModel(package: original.package)
        defer { reopened.close() }
        let controller = WhiteboardCanvasController(model: reopened)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        let text = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        #expect(text.text == "Persisted board text")
        let surface = try #require(controller.canvas.superview)
        #expect(abs(reopened.spec.center.x - 10) < 0.01)
        #expect(abs(reopened.spec.center.y + 70) < 0.01)
        #expect(abs(reopened.spec.zoom - zoom) < 0.0001)
        #expect(abs(controller.worldViewport.midX - 10) < 0.01)
        #expect(abs(controller.worldViewport.midY + 70) < 0.01)
        let restoredOffset = controller.scrollView.contentOffset
        text.selectedRange = NSRange(location: 3, length: 0)
        (text.delegate as? TextElementView)?.textViewDidChangeSelection(text)
        controller.apply()
        #expect(controller.scrollView.contentOffset == restoredOffset,
            "selection callbacks while displaying saved text must not scroll the board")
        let textPoint = text.convert(CGPoint(x: text.bounds.midX, y: text.bounds.midY), to: surface)
        let visibleText = text.convert(text.bounds, to: controller.scrollView).intersection(controller.scrollView.bounds)
        #expect(!visibleText.isNull && visibleText.width > 0 && visibleText.height > 0,
            "restoring the viewport must show the actual saved text")
        for mode in [EditorMode.view, .pen] {
            reopened.mode = mode
            controller.apply()
            let hit = try #require(surface.hitTest(textPoint, with: nil))
            #expect(hit === controller.canvas || hit.isDescendant(of: controller.canvas),
                "View and Pen must pass through displayed objects to the canvas")
        }
        reopened.mode = .text
        controller.apply()
        let hit = try #require(surface.hitTest(textPoint, with: nil))
        #expect(hit === text || hit.isDescendant(of: text))
        let blank = CGPoint(x: textPoint.x + 400, y: textPoint.y + 400)
        let blankHit = try #require(surface.hitTest(blank, with: nil))
        let textLayer = try #require(text.superview?.superview)
        #expect(blankHit === textLayer,
            "blank Text taps must reach the element layer beneath PencilKit")
        #expect(blankHit.isDescendant(of: controller.scrollView),
            "the text-placement gesture on the document scroll view must still own blank touches")
    }
}

/// Rebuilds snapshots through the real chunk reader, varying only an equivalent Set's storage order.
@MainActor private final class OrderedChunkSelectionHost: CanvasSelectionHost {
    let model: WhiteboardModel
    let sets: [Set<UUID>]
    private var readIndex = 0
    var selectionTools: CanvasSelectionTools { model.selectionTools }
    var selectionPackage: NotePackage { model.package }
    var selectionManifest: NoteManifest { model.manifest }
    var selectionCatalog: PackCatalog { model.catalog }

    init(model: WhiteboardModel, sets: [Set<UUID>]) { self.model = model; self.sets = sets }
    func selectionSnapshot() -> CanvasEditingSnapshot? {
        let ids = sets[readIndex % sets.count]
        readIndex += 1
        do {
            return CanvasEditingSnapshot(pageID: model.manifest.id,
                drawing: try model.drawing(for: ids, relativeTo: .zero), elements: model.spec.elements)
        } catch { Issue.record("Unexpected chunk read failure: \(error)"); return nil }
    }
    func commitSelection(_ snapshot: CanvasEditingSnapshot, name: String) -> Bool {
        Issue.record("Capturing a selected element must not mutate the whiteboard")
        return false
    }
    func installSelectionOverlay(_ overlay: CanvasSelectionOverlay) {}
    func selectionInsertionPoint() -> CGPoint { .zero }
    func selectionFailed(_ message: String) { Issue.record("Unexpected selection failure: \(message)") }
    func convertSelectionInk(_ drawing: PKDrawing) async throws -> PageElement? { nil }
}
