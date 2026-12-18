import SwiftUI

/// Fixed, bounded markers distinguish activation from save/presentation failures.
@MainActor enum LibraryCreationTrace {
    private static var count = 0
    private static var transitionCount = 0

    static func transition(_ event: String) {
        guard transitionCount < 32,
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-captureLibraryCreation") else { return }
        transitionCount += 1
        print("[Library transition] record=\(transitionCount) uptime=\(ProcessInfo.processInfo.systemUptime) event=\(event)")
    }

    static func begin() -> Bool {
        guard count < 4,
              Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES",
              ProcessInfo.processInfo.arguments.contains("-uiTesting"),
              ProcessInfo.processInfo.arguments.contains("-captureLibraryCreation") else { return false }
        count += 1
        print("[Library creation] activated")
        return true
    }
}

/// Creation commands are shared by the visible Add menu and optional background shortcuts.
struct LibraryCreationActions {
    struct Action: Identifiable {
        let id: String
        let title: String
        let perform: () -> Void
    }

    var note: () -> Void
    var notebook: () -> Void
    var whiteboard: () -> Void
    var folder: () -> Void
    var scan: (() -> Void)?
    var importFiles: () -> Void

    var backgroundActions: [Action] {
        var actions: [Action] = [
            .init(id: "note", title: "New Note", perform: note),
            .init(id: "notebook", title: "New Notebook…", perform: notebook),
            .init(id: "whiteboard", title: "New Whiteboard", perform: whiteboard),
            .init(id: "folder", title: "New Folder", perform: folder),
        ]
        if let scan { actions.append(.init(id: "scan", title: "Scan Documents", perform: scan)) }
        actions.append(.init(id: "import", title: "Import…", perform: importFiles))
        return actions
    }
}

struct LibraryCreationMenu: View {
    var actions: LibraryCreationActions

    var body: some View {
        Button(action: actions.note) { Label("New Note", systemImage: "square.and.pencil") }
        Button(action: actions.notebook) { Label("New Notebook…", systemImage: "book.closed") }
            .accessibilityIdentifier("create-notebook")
        Button(action: actions.whiteboard) { Label("New Whiteboard", systemImage: "rectangle.and.pencil.and.ellipsis") }
            .accessibilityIdentifier("create-whiteboard")
        Button(action: actions.folder) { Label("New Folder", systemImage: "folder.badge.plus") }
            .accessibilityIdentifier("create-folder")
        Divider()
        if let scan = actions.scan {
            Button(action: scan) { Label("Scan Documents", systemImage: "doc.viewfinder") }
                .accessibilityIdentifier("scan-documents")
        }
        Button(action: actions.importFiles) { Label("Import…", systemImage: "square.and.arrow.down") }
            .accessibilityIdentifier("import-files")
    }
}
