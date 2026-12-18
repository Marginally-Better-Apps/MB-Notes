import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct WhiteboardTests {
    private func package() throws -> NotePackage {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("whiteboard-\(UUID().uuidString)")
        return try NotePackage.create(at: root, manifest: NoteFactory.whiteboard(title: "Board", accentColor: "#8056F6"))
    }
    private func ink(x: CGFloat = 100, y: CGFloat = 100, count: Int = 1) -> PKDrawing {
        let strokes = (0..<count).map { i in
            let points = [PKStrokePoint(location: CGPoint(x: x, y: y + CGFloat(i)), timeOffset: 0, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
                          PKStrokePoint(location: CGPoint(x: x + 100, y: y + CGFloat(i)), timeOffset: 0.1, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)]
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date().addingTimeInterval(Double(i))))
        }
        return PKDrawing(strokes: strokes)
    }

    // PencilKit retains transforms in its stroke representation. Compare visible ink
    // rather than encoded identity after moving through chunk coordinates.
    private func expectSameInk(_ actual: PKDrawing, _ expected: PKDrawing) throws {
        #expect(actual.strokes.count == expected.strokes.count)
        for (a, b) in zip(actual.strokes, expected.strokes) {
            #expect(a.ink.inkType == b.ink.inkType)
            #expect(a.ink.color == b.ink.color)
            #expect(a.path.count == b.path.count)
            for (ap, bp) in zip(a.path, b.path) {
                let av = ap.location.applying(a.transform)
                let bv = bp.location.applying(b.transform)
                #expect(abs(av.x - bv.x) < 0.001)
                #expect(abs(av.y - bv.y) < 0.001)
                #expect(ap.size == bp.size)
                #expect(abs(ap.force - bp.force) < 0.001)
            }
        }
    }

    @Test func farAwayInkAndCrossCellStrokesSurviveRestartWithRedo() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        let origin = CGPoint(x: 10_000_000, y: -10_000_000)
        let drawing = ink(x: 2020)
        model.rememberViewport(center: CGPoint(x: origin.x + 2000, y: origin.y + 1000), zoom: 1.5)
        try model.commit(drawing, relativeTo: origin, replacing: [])
        let viewport = CGRect(x: origin.x, y: origin.y, width: 4096, height: 4096)
        try expectSameInk(model.drawing(for: model.chunks(in: viewport), relativeTo: origin), drawing)
        model.undo()
        model.close()
        let reopened = try WhiteboardModel(package: package)
        #expect(reopened.spec.center == CanvasPoint(x: origin.x + 2000, y: origin.y + 1000))
        #expect(reopened.spec.zoom == 1.5)
        #expect(reopened.canRedo)
        reopened.redo()
        try expectSameInk(reopened.drawing(for: reopened.chunks(in: viewport), relativeTo: origin), drawing)
        #expect(reopened.chunks(in: CGRect(x: 0, y: 0, width: 1000, height: 1000)).isEmpty)
        reopened.close()
    }

    @Test func denseInkIsChunkedAndDistantFilesStayOutOfMemory() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        try model.commit(ink(count: 600), relativeTo: .zero, replacing: [])
        #expect(model.spec.chunks.count == 3)
        #expect(model.spec.chunks.allSatisfy { $0.strokeCount <= 256 })
        for i in 1...40 { try model.commit(ink(), relativeTo: CGPoint(x: CGFloat(i) * 4096, y: 0), replacing: []) }
        model.save()
        let reopened = try WhiteboardModel(package: package)
        #expect(reopened.cachedChunkCount == 0)
        for i in 0...40 {
            let rect = CGRect(x: CGFloat(i) * 4096, y: 0, width: 1000, height: 1000)
            _ = try reopened.drawing(for: reopened.chunks(in: rect), relativeTo: rect.origin)
        }
        #expect(reopened.cachedChunkCount <= 32)
        model.close(); reopened.close()
    }

    @Test func viewportRebasingPreservesWorldPositionAndInk() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        try model.commit(ink(), relativeTo: CGPoint(x: -1_000_000, y: 1_000_000), replacing: [])
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        let point = CGPoint(x: -999_850, y: 1_000_100)
        controller.move(to: point)
        #expect(abs(controller.worldViewport.midX - point.x) < 0.01)
        #expect(abs(controller.worldViewport.midY - point.y) < 0.01)
        #expect(controller.canvas.drawing.strokes.count == 1)
        controller.move(to: .zero)
        #expect(controller.canvas.drawing.strokes.isEmpty)
        controller.move(to: point)
        #expect(controller.canvas.drawing.strokes.count == 1)
        model.close()
    }

    @Test func failedHistoryCommandsKeepThePublishedInkAndCanRetryThroughRecovery() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        defer { model.close() }
        let drawing = ink()
        try model.commit(drawing, relativeTo: .zero, replacing: [])
        let spec = model.spec
        let revision = model.revision
        let journalURL = package.url.appendingPathComponent("history/whiteboard.json")
        let recoveryURL = package.url.appendingPathComponent("whiteboard-recovery.json")
        try FileManager.default.removeItem(at: journalURL)
        try FileManager.default.createDirectory(at: journalURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        // There is no dirty controller here: the undo candidate itself fails IO.
        model.undo()
        #expect(model.errorMessage != nil)
        #expect(model.spec == spec)
        #expect(model.revision == revision)
        #expect(model.canUndo && !model.canRedo)
        let viewport = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        try expectSameInk(model.drawing(for: model.chunks(in: viewport), relativeTo: .zero), drawing)
        try FileManager.default.removeItem(at: recoveryURL)
        model.errorMessage = nil
        model.undo()
        #expect(model.errorMessage == nil)
        #expect(model.spec.chunks.isEmpty)
        #expect(!model.canUndo && model.canRedo)
        let undone = try #require(try package.readWhiteboardUndo())
        #expect(undone.current.isEmpty && undone.undo.isEmpty && undone.redo.count == 1)
        #expect(undone.referencedIDs == Set(spec.chunks.map(\.id)))
        // Redo must preserve its stacks and visible state on the same real failure.
        try FileManager.default.removeItem(at: recoveryURL)
        try FileManager.default.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        let undoneRevision = model.revision
        model.redo()
        #expect(model.errorMessage != nil)
        #expect(model.spec.chunks.isEmpty)
        #expect(model.revision == undoneRevision)
        #expect(!model.canUndo && model.canRedo)
        try FileManager.default.removeItem(at: recoveryURL)
        model.errorMessage = nil
        model.redo()
        #expect(model.errorMessage == nil)
        #expect(model.spec == spec)
        #expect(model.canUndo && !model.canRedo)
        let redone = try #require(try package.readWhiteboardUndo())
        let redoneStorageRevision = try #require(redone.storageRevision)
        let undoneStorageRevision = try #require(undone.storageRevision)
        #expect(redoneStorageRevision > undoneStorageRevision)
        #expect(redone.undo.count == 1 && redone.redo.isEmpty)
        model.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        #expect(reopened.canUndo && !reopened.canRedo)
        #expect(reopened.spec.chunks == spec.chunks)
        try expectSameInk(reopened.drawing(for: reopened.chunks(in: viewport), relativeTo: .zero), drawing)
    }

    @Test(arguments: [false, true])
    func closingAnUnlaidOutControllerPreservesTheSavedViewport(loadView: Bool) throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let saved = try WhiteboardModel(package: package)
        let center = CanvasPoint(x: 120.5, y: -840.25)
        saved.rememberViewport(center: center.cgPoint, zoom: 1.5)
        saved.close()
        let reopened = try WhiteboardModel(package: package)
        let controller = WhiteboardCanvasController(model: reopened)
        if loadView { controller.loadViewIfNeeded() }
        WhiteboardCanvasRepresentable.dismantleUIViewController(controller, coordinator: ())
        #expect(reopened.spec.center == center)
        #expect(reopened.spec.zoom == 1.5)
        let stored = try #require(try package.readManifest().whiteboard)
        #expect(stored.center == center)
        #expect(stored.zoom == 1.5)
        let history = try #require(try package.readWhiteboardUndo())
        #expect(history.center == center)
        #expect(history.zoom == 1.5)
    }

    @Test func textResizeHistorySurvivesRestartAndDoesNotReplaceInk() throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        let drawing = ink()
        try model.commit(drawing, relativeTo: .zero, replacing: [])
        let text = PageElement.text("Text alongside ink", frame: Rect(x: 10_000_000, y: -10_000_000, width: 300, height: 40))
        model.addElement(text)
        var resized = text
        resized.frame.width = 150; resized.frame.height = 80
        model.updateElement(resized)
        model.undo()
        #expect(model.spec.elements == [text])
        model.close()
        let reopened = try WhiteboardModel(package: package)
        #expect(reopened.canRedo)
        reopened.redo()
        #expect(reopened.spec.elements == [resized])
        try expectSameInk(reopened.drawing(for: reopened.chunks(in: CGRect(x: 0, y: 0, width: 1000, height: 1000)), relativeTo: .zero), drawing)
        reopened.undo()
        reopened.undo()
        #expect(reopened.spec.elements.isEmpty)
        #expect(!reopened.spec.chunks.isEmpty)
        reopened.close()
    }

    @Test(arguments: [false, true])
    func failedJournalWriteLeavesInkRetryableWithoutDuplicateChunks(replacingExistingInk: Bool) throws {
        let package = try package()
        defer { try? FileManager.default.removeItem(at: package.url) }
        let model = try WhiteboardModel(package: package)
        defer { model.close() }
        let original = ink(x: 80)
        if replacingExistingInk { try model.commit(original, relativeTo: .zero, replacing: []) }
        let annotation = PageElement.text("Saved annotation", frame: Rect(x: 10, y: 10, width: 160, height: 40))
        model.addElement(annotation)
        let controller = WhiteboardCanvasController(model: model)
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 430, height: 800)
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        #expect(model.errorMessage == nil)
        let spec = model.spec
        let revision = model.revision
        let loadedIDs = controller.loadedIDs
        let hadUndo = model.canUndo
        let originalUndoCount = try package.readWhiteboardUndo()?.undo.count ?? 0
        let inkDirectory = package.url.appendingPathComponent("ink", isDirectory: true)
        let originalFiles = Set(try FileManager.default.contentsOfDirectory(at: inkDirectory, includingPropertiesForKeys: nil))
        let journalURL = package.url.appendingPathComponent("history/whiteboard.json")
        let recoveryURL = package.url.appendingPathComponent("whiteboard-recovery.json")
        if FileManager.default.fileExists(atPath: journalURL.path) { try FileManager.default.removeItem(at: journalURL) }
        // Real filesystem failure: an atomic file write cannot replace this directory.
        try FileManager.default.createDirectory(at: journalURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: recoveryURL, withIntermediateDirectories: true)
        let updated = ink(x: 160)
        controller.canvasViewDidBeginUsingTool(controller.canvas)
        controller.canvas.drawing = updated.transformed(using: CGAffineTransform(
            translationX: -controller.worldOrigin.x, y: -controller.worldOrigin.y))
        controller.canvasViewDrawingDidChange(controller.canvas)
        controller.canvasViewDidEndUsingTool(controller.canvas)
        controller.flush()
        #expect(model.errorMessage != nil, "the actual journal IO failure must be reported")
        #expect(model.spec == spec)
        #expect(model.revision == revision)
        #expect(controller.loadedIDs == loadedIDs)
        #expect(model.canUndo == hadUndo)
        #expect(!model.canRedo)
        #expect(controller.canvas.drawing.strokes.count == 1, "failed persistence keeps the user's pending ink")
        #expect(Set(try FileManager.default.contentsOfDirectory(at: inkDirectory, includingPropertiesForKeys: nil)) == originalFiles,
            "failed candidate files must be cleaned up without touching original ink")
        let pendingDrawing = controller.canvas.drawing
        model.undo()
        model.redo()
        #expect(model.spec == spec, "history commands must not advance while dirty ink cannot reach either journal slot")
        #expect(model.revision == revision)
        #expect(controller.canvas.drawing == pendingDrawing)
        let origin = controller.worldOrigin
        let offset = controller.scrollView.contentOffset
        controller.move(to: CGPoint(x: 50_000, y: -50_000))
        #expect(controller.worldOrigin == origin, "an unsuccessful flush must not rebase pending ink")
        #expect(controller.scrollView.contentOffset == offset)
        #expect(controller.loadedIDs == loadedIDs)
        #expect(controller.canvas.drawing == pendingDrawing)
        // An in-progress object edit changes the revision and asks apply() to reload
        // the viewport. That reload must preserve ink whose journal still cannot save.
        var updatedAnnotation = annotation
        updatedAnnotation.text?.string = "Annotation edited during failed ink save"
        model.updateElement(updatedAnnotation, undoable: false)
        controller.apply()
        #expect(controller.worldOrigin == origin)
        #expect(controller.loadedIDs == loadedIDs)
        #expect(controller.canvas.drawing == pendingDrawing, "a failed flush must not reload older ink over the pending drawing")
        // Leave the primary blocked. A durable recovery journal must support retry,
        // closing, reopening and real ink undo/redo without repairing that path.
        try FileManager.default.removeItem(at: recoveryURL)
        controller.flush()
        let journal = try #require(try package.readWhiteboardUndo())
        #expect(model.spec.chunks.count == 1)
        #expect(controller.loadedIDs.count == 1)
        #expect(journal.current == model.spec.chunks)
        #expect(journal.undo.count == originalUndoCount + 1)
        #expect(journal.currentElements == [updatedAnnotation])
        #expect(FileManager.default.fileExists(atPath: recoveryURL.path))
        try expectSameInk(model.drawing(for: controller.loadedIDs, relativeTo: .zero), updated)
        controller.flush()
        #expect(try package.readWhiteboardUndo()?.undo.count == journal.undo.count,
            "a completed retry must not create another history step")
        controller.shutDown()
        model.close()
        #expect(try package.readManifest().whiteboard?.chunks.count == 1)
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        let viewport = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        #expect(reopened.spec.chunks.count == 1)
        #expect(reopened.spec.elements == [updatedAnnotation])
        try expectSameInk(reopened.drawing(for: reopened.chunks(in: viewport), relativeTo: .zero), updated)
        reopened.undo()
        let undone = try reopened.drawing(for: reopened.chunks(in: viewport), relativeTo: .zero)
        if replacingExistingInk { try expectSameInk(undone, original) }
        else { #expect(undone.strokes.isEmpty) }
        reopened.redo()
        try expectSameInk(reopened.drawing(for: reopened.chunks(in: viewport), relativeTo: .zero), updated)
    }

}
