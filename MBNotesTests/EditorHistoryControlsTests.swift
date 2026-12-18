import Testing
import UIKit
@testable import MBNotes

@MainActor
struct EditorHistoryControlsTests {
    @Test func refreshKeepsNativeControlsAndTheCurrentActionDuringAPress() {
        var originalCalls = 0
        var updatedCalls = 0
        var redoCalls = 0
        let coordinator = EditorHistoryControls.Coordinator(
            onUndo: { originalCalls += 1 }, onRedo: { redoCalls += 1 })
        let view = EditorHistoryButtonsView(coordinator: coordinator)
        view.frame = CGRect(x: 0, y: 0, width: 88, height: 44)
        view.layoutIfNeeded()
        view.update(canUndo: true, canRedo: false, undoLabel: "Undo Stroke",
                    redoLabel: "Redo", identifierPrefix: "editor-")
        let undo = view.undoButton, redo = view.redoButton
        #expect(undo.frame == CGRect(x: 0, y: 0, width: 44, height: 44))
        #expect(redo.frame == CGRect(x: 44, y: 0, width: 44, height: 44))
        #expect(undo.isEnabled && !redo.isEnabled)
        #expect(undo.accessibilityIdentifier == "editor-undo")
        #expect(redo.accessibilityIdentifier == "editor-redo")

        undo.isHighlighted = true
        coordinator.onUndo = { updatedCalls += 1 }
        view.update(canUndo: true, canRedo: false, undoLabel: "Undo Convert to Text",
                    redoLabel: "Redo", identifierPrefix: "editor-")
        #expect(view.undoButton === undo && view.redoButton === redo)
        #expect(undo.isHighlighted && undo.isEnabled)
        #expect(undo.accessibilityLabel == "Undo Convert to Text")
        undo.sendActions(for: .primaryActionTriggered)
        #expect(originalCalls == 0 && updatedCalls == 1)

        undo.isHighlighted = false
        view.update(canUndo: false, canRedo: true, undoLabel: "Undo",
                    redoLabel: "Redo Convert to Text", identifierPrefix: "editor-")
        #expect(!undo.isEnabled && redo.isEnabled)
        #expect(view.undoButton === undo && view.redoButton === redo)
        #expect(redo.accessibilityLabel == "Redo Convert to Text")
        redo.sendActions(for: .primaryActionTriggered)
        #expect(redoCalls == 1)
    }
}
