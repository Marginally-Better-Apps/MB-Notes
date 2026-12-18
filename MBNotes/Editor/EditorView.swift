import NoteEngine
import SwiftUI

struct EditorView: View {
    let package: NotePackage
    var initialPageID: UUID?
    var onClose: () -> Void
    @Environment(AppModel.self) private var app
    @State private var whiteboard: WhiteboardModel?
    @State private var model: EditorModel?
    @State private var loadError: String?

    var body: some View {
        Group {
            if let whiteboard {
                WhiteboardEditorView(model: whiteboard, onClose: onClose)
            } else if let model {
                EditorContent(model: model, initialPageID: initialPageID, onClose: onClose)
            } else if let loadError {
                ContentUnavailableView("Couldn't Open This Note", systemImage: "exclamationmark.triangle", description: Text(loadError))
                    .overlay(alignment: .topLeading) {
                        Button("Close", action: onClose).padding()
                    }
            } else {
                ProgressView()
            }
        }
        .onAppear { LibraryCreationTrace.transition("editor-appeared") }
        .onDisappear { LibraryCreationTrace.transition("editor-disappeared") }
        .task {
            guard whiteboard == nil, model == nil, loadError == nil else { return }
            LibraryCreationTrace.transition("editor-load-begin")
            do {
                if try package.readManifest().kind == .whiteboard {
                    whiteboard = try WhiteboardModel(package: package, catalog: app.catalog)
                } else {
                    model = try EditorModel(package: package, catalog: app.catalog)
                }
                LibraryCreationTrace.transition("editor-load-ready")
            } catch {
                LibraryCreationTrace.transition("editor-load-failed")
                loadError = error.localizedDescription
            }
        }
    }
}
