import NoteEngine
import SwiftUI

struct PageOutlineEditor: View {
    let model: EditorModel
    let pageID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var depth: Int

    init(model: EditorModel, page: PageSpec) {
        self.model = model
        pageID = page.id
        _title = State(initialValue: page.navigation.outlineTitle ?? "")
        _depth = State(initialValue: page.navigation.outlineDepth)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Outline Title", text: $title).accessibilityIdentifier("page-outline-title")
                    Picker("Level", selection: $depth) {
                        ForEach(0..<3) { level in Text("Level \(level + 1)").tag(level) }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("page-outline-level")
                }
                if !title.isEmpty {
                    Section { Button("Remove Outline", role: .destructive) { model.setPageOutline(pageID, title: "", depth: 0); dismiss() }.accessibilityIdentifier("page-outline-remove") }
                }
            }
            .navigationTitle("Page Outline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("page-outline-cancel") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", role: .confirm) { model.setPageOutline(pageID, title: title, depth: depth); dismiss() }.accessibilityIdentifier("page-outline-save")
                }
            }
        }
    }
}
