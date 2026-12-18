import NoteEngine
import SwiftUI

struct TapePickerSheet: View {
    let onInsert: (TapeContent) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var color = BrandPalette.peach

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NativeColorPickerRow(label: "Tape Color", color: $color)
                        .accessibilityIdentifier("tape-color-picker")
                }
                Section {
                    Text("Tap tape with your finger in View mode to reveal or cover the answer. Use Select to move, resize, or remove it.")
                        .font(.body)
                }
            }
            .navigationTitle("Study Tape")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("tape-picker-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onInsert(TapeContent(color: color))
                        dismiss()
                    }
                    .accessibilityIdentifier("tape-picker-add")
                }
            }
        }
    }
}
