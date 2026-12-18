import Foundation

/// Share providers read package files only after the canvas has committed its current edit.
@MainActor
enum EditorSharePreparation {
    static func note(_ model: EditorModel, recognizeHandwriting: Bool = false) async throws {
        model.canvas?.endTextEditing()
        if model.mode == .text { model.mode = .view }
        model.canvas?.flushInk()
        model.save()
        if let message = model.errorMessage { throw SaveFailure(message: message) }
        if recognizeHandwriting { await model.recognizeAll() }
    }

    static func whiteboard(_ model: WhiteboardModel) throws {
        model.controller?.endTextEditing()
        model.controller?.flush()
        model.controller?.rememberViewport()
        model.save()
        if let message = model.errorMessage { throw SaveFailure(message: message) }
    }

    private struct SaveFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
