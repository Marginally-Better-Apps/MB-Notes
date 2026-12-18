import NoteEngine
import SwiftUI

struct LibraryOptionsMenu: View {
    @Binding var layout: String
    @Binding var sort: String
    var canSelect: Bool
    var select: () -> Void

    var body: some View {
        Menu {
            Button(action: select) { Label("Select", systemImage: "checkmark.circle") }
                .accessibilityIdentifier("library-select-button")
                .disabled(!canSelect)
            Divider()
            Picker("Layout", selection: $layout) {
                Label("Gallery", systemImage: "square.grid.2x2").tag(LibraryLayout.gallery.rawValue)
                Label("List", systemImage: "list.bullet").tag(LibraryLayout.list.rawValue)
            }
            .pickerStyle(.inline)
            Menu {
                Picker("Sort By", selection: $sort) {
                    Text("Date Edited").tag(LibrarySort.modified.rawValue)
                    Text("Date Created").tag(LibrarySort.created.rawValue)
                    Text("Title").tag(LibrarySort.name.rawValue)
                }
            } label: { Label("Sort By", systemImage: "arrow.up.arrow.down") }
            Divider()
            Button { NotificationCenter.default.post(name: .showLibrarySettings, object: nil) } label: {
                Label("Settings", systemImage: "gearshape")
            }
            .accessibilityIdentifier("library-settings-button")
        } label: {
            Label("More", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .font(.system(size: 20))
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
        .accessibilityIdentifier("library-options-button")
    }
}
