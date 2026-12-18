import NoteEngine
import SwiftUI

struct CanvasSelectionMenu: View {
    @Bindable var tools: CanvasSelectionTools
    var prefix: String
    var perform: (CanvasEditingCommand) -> Void
    var options: () -> Void
    var saveElement: () -> Void

    var body: some View {
        Menu {
            if tools.hasSelection { selectedCommands }
            selectionSetup
            Button("Paste Content") { perform(.paste) }.disabled(!tools.canPaste).accessibilityIdentifier(prefix + "selection-paste")
        } label: { Label("Lasso", systemImage: "lasso") }
        .accessibilityIdentifier(prefix + "canvas-selection")
    }

    private var selectionSetup: some View {
        Group {
            Button("Freehand Lasso") { perform(.activateLasso(rectangle: false)) }
                .accessibilityIdentifier(prefix + "lasso-freehand")
            Button("Rectangle Lasso") { perform(.activateLasso(rectangle: true)) }
                .accessibilityIdentifier(prefix + "lasso-rectangle")
            Button("Selection Options") { options() }.accessibilityIdentifier(prefix + "selection-options")
        }
    }

    private var selectedCommands: some View {
        Section("\(tools.selectedStrokeCount) Strokes, \(tools.selectedElementCount) Objects") {
            Button("Copy Selection") { perform(.copy) }.accessibilityIdentifier(prefix + "selection-copy")
            Button("Cut Selection") { perform(.cut) }.accessibilityIdentifier(prefix + "selection-cut")
            Button("Duplicate Selection") { perform(.duplicate) }.accessibilityIdentifier(prefix + "selection-duplicate-content")
            Button("Save as Element") {
                perform(.captureElement)
                if tools.capturedElement != nil { saveElement() }
            }.accessibilityIdentifier(prefix + "selection-save-element")
            if tools.canRecolorSelection {
                Menu("Color") {
                    Button("Violet") { perform(.recolor("#4C3AD6")) }.accessibilityIdentifier(prefix + "selection-violet")
                    Button("Pink") { perform(.recolor("#F76CA0")) }
                    Button("Black") { perform(.recolor("#1C1C1E")) }
                    Button("Custom Color") { options() }
                }.accessibilityIdentifier(prefix + "selection-color")
            }
            Menu("Transform") {
                Button("Larger") { perform(.resize(1.25)) }.accessibilityIdentifier(prefix + "selection-larger")
                Button("Smaller") { perform(.resize(0.8)) }
                Button("Rotate Clockwise") { perform(.rotate(.pi / 2)) }.accessibilityIdentifier(prefix + "selection-rotate")
                Button("Move Right") { perform(.move(CGPoint(x: 20, y: 0))) }.accessibilityIdentifier(prefix + "selection-move-right")
            }
            if tools.selectedStrokeCount > 0 {
                Button("Convert Handwriting") { perform(.convertHandwriting) }
                    .accessibilityIdentifier(prefix + "selection-convert")
            }
            Button("Delete Selection", role: .destructive) { perform(.delete) }.accessibilityIdentifier(prefix + "selection-delete-content")
        }
    }
}

struct CanvasSelectionOptionsSheet: View {
    @Bindable var tools: CanvasSelectionTools
    var perform: (CanvasEditingCommand) -> Void
    @State private var color = "#4C3AD6"
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("Select") {
                    Toggle("Ink", isOn: $tools.includesInk).accessibilityIdentifier("selection-filter-ink")
                    Toggle("Text", isOn: $tools.includesText).accessibilityIdentifier("selection-filter-text")
                    Toggle("Images and Stickers", isOn: $tools.includesImages).accessibilityIdentifier("selection-filter-images")
                    Toggle("Shapes and Tape", isOn: $tools.includesShapes).accessibilityIdentifier("selection-filter-shapes")
                }
                Section("Color") {
                    NativeColorPickerRow(color: $color)
                        .accessibilityIdentifier("selection-color-picker")
                    LabeledContent("HEX Color") {
                        TextField("#4C3AD6", text: $color).textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("selection-color-hex")
                    }
                    if ColorSpec.hex(color) == nil {
                        Text("Enter a valid HEX color, such as #4C3AD6.").foregroundStyle(.secondary)
                            .accessibilityIdentifier("selection-color-invalid")
                    }
                    if tools.hasSelection && !tools.canRecolorSelection {
                        Text("Images and stickers keep their original colors. Select ink, text, shapes or tape to change color.")
                            .foregroundStyle(.secondary).accessibilityIdentifier("selection-color-unavailable")
                    }
                    Button("Apply to Selection") { perform(.recolor(color)); dismiss() }.disabled(!tools.canRecolorSelection || ColorSpec.hex(color) == nil)
                        .accessibilityIdentifier("selection-color-apply")
                }
            }.navigationTitle("Selection Options").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    CanvasKeyboardResponderTrace.recordEvent(.selectionOptionsDoneBeforeDismiss)
                    dismiss()
                    CanvasKeyboardResponderTrace.recordEvent(.selectionOptionsDoneAfterDismiss)
                }.accessibilityIdentifier("selection-options-done")
            } }
        }
    }
}
