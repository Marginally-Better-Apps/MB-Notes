import SwiftUI
import UIKit

struct SaveElementUnavailableSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ContentUnavailableView("No Selection", systemImage: "lasso",
                description: Text("Select some ink or objects, then choose Save as Element."))
                .navigationTitle("Save Element").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("save-element-unavailable-close")
                } }
        }
    }
}

struct SaveElementSheet: View {
    let clipboard: CanvasSelectionClipboard
    var onSaved: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var error: String?
    @State private var preview: UIImage?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name).accessibilityIdentifier("save-element-name")
                    if let image = preview {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160).accessibilityHidden(true)
                    }
                }
                if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("save-element-error") } }
            }
            .navigationTitle("Save Element")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("save-element-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do { try SavedElementStore.shared.save(name: name, clipboard: clipboard); onSaved?(); dismiss() }
                        catch { self.error = error.localizedDescription }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("save-element-save")
                }
            }
            .onAppear { if preview == nil { preview = SavedElementPreview.image(for: clipboard) } }
        }
    }
}

struct SavedElementsSheet: View {
    let onInsert: (CanvasSelectionClipboard) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var store = SavedElementStore.shared
    @State private var renaming: SavedElementSummary?
    @State private var renameName = ""
    @State private var deleting: SavedElementSummary?

    var body: some View {
        NavigationStack {
            List {
                if let error = store.errorMessage {
                    Section {
                        Text(error).foregroundStyle(.red).accessibilityIdentifier("saved-elements-error")
                        Button("Retry", action: store.refresh)
                            .accessibilityIdentifier("saved-elements-retry")
                    }
                }
                if store.records.isEmpty {
                    Text("Select content, then choose Save as Element to reuse it in another note.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.records) { record in
                    HStack(spacing: 12) {
                        Button {
                            do {
                                let selected = try store.load(id: record.id)
                                onInsert(selected.clipboard)
                                dismiss()
                            } catch { store.errorMessage = error.localizedDescription }
                        } label: {
                            HStack(spacing: 12) {
                                if let preview = store.preview(for: record.id) {
                                    Image(uiImage: preview).resizable().scaledToFit().frame(width: 56, height: 44).accessibilityHidden(true)
                                }
                                Text(record.name).foregroundStyle(.primary)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(record.name)
                        .accessibilityIdentifier("saved-element-" + record.name)
                        Menu {
                            Button("Rename") { renaming = record; renameName = record.name }
                                .accessibilityIdentifier("saved-element-rename")
                            Button("Delete", role: .destructive) { deleting = record }
                                .accessibilityIdentifier("saved-element-delete")
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Options for " + record.name)
                        .accessibilityIdentifier("saved-element-actions-" + record.name)
                    }
                }
            }
            .navigationTitle("Saved Elements")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("saved-elements-close")
                }
            }
            .alert("Rename Element", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Name", text: $renameName).accessibilityIdentifier("saved-element-rename-name")
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Rename") {
                    guard let record = renaming else { return }
                    do { try store.rename(id: record.id, name: renameName) }
                    catch { store.errorMessage = error.localizedDescription }
                    renaming = nil
                }
            }
            .confirmationDialog("Delete saved element?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    guard let record = deleting else { return }
                    do { try store.delete(id: record.id) }
                    catch { store.errorMessage = error.localizedDescription }
                    deleting = nil
                }
                .accessibilityIdentifier("saved-element-delete-confirm")
                Button("Cancel", role: .cancel) { deleting = nil }
            }
        }
        .onAppear { store.refresh() }
    }
}
