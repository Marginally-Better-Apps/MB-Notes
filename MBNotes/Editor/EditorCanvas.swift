import NoteEngine
import SwiftUI

/// What the focused editor can do, for menu-bar commands.
struct EditorActions {
    var undo: () -> Void
    var redo: () -> Void
    var canUndo: Bool
    var canRedo: Bool
    var setMode: (EditorMode) -> Void
    var deleteSelection: () -> Void
}

extension FocusedValues {
    @Entry var editorActions: EditorActions?
}

struct NoteCanvasRepresentable: UIViewControllerRepresentable {
    let model: EditorModel
    @Environment(\.theme) private var theme

    func makeUIViewController(context: Context) -> NoteCanvasController {
        let controller = NoteCanvasController(model: model)
        model.canvas = controller
        return controller
    }

    func updateUIViewController(_ controller: NoteCanvasController, context: Context) {
        // Reading these registers observation so SwiftUI calls back when they change.
        _ = model.layoutVersion
        _ = model.mode
        _ = model.convertMode
        _ = model.fingerDrawing
        _ = model.shapeSnapping
        _ = model.pageAxis
        _ = model.pendingScroll
        _ = model.selection
        _ = model.writingTools.revision
        _ = model.selectionTools.configuration
        controller.view.tintColor = UIColor(theme.accent)
        controller.view.backgroundColor = UIColor(theme.canvasBackdrop)
        controller.updateGestureSettings()
        controller.requestApply()
    }

    static func dismantleUIViewController(_ controller: NoteCanvasController, coordinator: ()) {
        withExtendedLifetime(controller) { controller.model.close() }
    }
}
