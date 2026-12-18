import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct InkHistoryResponderTests {
    @Test func noteHistoryRoutesCommandsWithoutFictitiousNativeUndoGroupEvents() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("history-responder-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: url) }
        let package = try NotePackage.create(at: url, manifest: NoteFactory.note(title: "History responder",
            accentColor: "#8056F6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty))
        let model = try EditorModel(package: package, catalog: .empty)
        defer { model.close() }
        let page = try #require(model.manifest.pages.first?.id)
        let points = [CGPoint(x: 20, y: 40), CGPoint(x: 80, y: 40)].enumerated().map { index, point in
            PKStrokePoint(location: point, timeOffset: Double(index) * 0.1,
                size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black),
            path: PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1_700_000_000)))
        let responder = PageInkUndoManager(); responder.model = model
        var availableNotifications = 0, nativeCompletionNotifications = 0
        var nativeWasUndoing = false, modelWasUndoing = false
        let availability = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidCloseUndoGroup,
            object: responder, queue: .main) { _ in availableNotifications += 1 }
        let nativeUndo = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidUndoChange,
            object: responder, queue: .main) { _ in nativeCompletionNotifications += 1 }
        let nativeRedo = NotificationCenter.default.addObserver(forName: .NSUndoManagerDidRedoChange,
            object: responder, queue: .main) { _ in nativeCompletionNotifications += 1 }
        defer { [availability, nativeUndo, nativeRedo].forEach(NotificationCenter.default.removeObserver) }
        model.commitInk(PKDrawing(strokes: [stroke]), onPage: page)
        #expect(responder.canUndo && !responder.canRedo)
        #expect(responder.undoActionName == "Stroke")
        #expect(availableNotifications == 0, "Document commit must not publish a native canvas undo group")
        responder.undo()
        #expect(model.drawing(for: page).strokes.isEmpty)
        #expect(!responder.canUndo && responder.canRedo)
        #expect(availableNotifications == 0)
        #expect(nativeCompletionNotifications == 0)
        responder.redo()
        #expect(model.drawing(for: page).strokes.count == 1)
        #expect(responder.canUndo && !responder.canRedo)
        #expect(availableNotifications == 0)
        #expect(nativeCompletionNotifications == 0)
        // Observe Apple's actual executing handler, independent of whether its
        // Will notification precedes or follows the isUndoing state transition.
        model.undoManager.beginUndoGrouping()
        model.undoManager.registerUndo(withTarget: responder) { manager in
            modelWasUndoing = model.undoManager.isUndoing
            nativeWasUndoing = manager.isUndoing
        }
        model.undoManager.endUndoGrouping()
        model.undoManager.undo()
        #expect(modelWasUndoing && !nativeWasUndoing)
        #expect(availableNotifications == 0)
        #expect(nativeCompletionNotifications == 0)
    }
}
