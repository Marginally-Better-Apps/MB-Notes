import NoteEngine
import SwiftUI

struct WritingToolsSheet: View {
    @Bindable var settings: WritingToolSettings
    var clearPage: () -> Void
    var clearTitle = "Clear Page"
    var clearMessage = "Remove ink and objects from this page. You can undo this change."
    var onFinish: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var colorHex = ""
    @State private var confirmClear = false
    @FocusState private var hexFocused: Bool
    private var canInk: Bool { settings.configuration.tool.inkType != nil }
    private var validColor: Bool { ColorSpec.hex(colorHex) != nil }

    var body: some View {
        NavigationStack {
            Form {
                toolSection
                if canInk { inkSection }
                if settings.configuration.tool == .eraser { eraserSection }
                favoritesSection
                drawingSection
            }
            .scrollDismissesKeyboard(.interactively)
            .accessibilityIdentifier("writing-tools-form")
            .navigationTitle("Drawing Tools").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton().accessibilityIdentifier("writing-presets-edit") }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        WritingToolsDoneEventDiagnostics.record("closure-entry")
                        endColorEditing()
                        WritingToolsDoneEventDiagnostics.record("after-end-color-editing")
                        settings.selectedColor = colorHex
                        onFinish()
                        WritingToolsDoneEventDiagnostics.record("after-on-finish")
                        WritingToolsDoneEventDiagnostics.record("before-dismiss")
                        dismiss()
                        WritingToolsDoneEventDiagnostics.record("after-dismiss")
                    }
                        .disabled(canInk && !validColor).accessibilityIdentifier("writing-tools-done")
                }
            }
            .onAppear { endColorEditing(); colorHex = settings.selectedColor }
            .alert(clearTitle + "?", isPresented: $confirmClear) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) { clearPage(); dismiss() }.accessibilityIdentifier("writing-clear-confirm")
            } message: { Text(clearMessage) }
        }
    }

    private var toolSection: some View {
        Section("Tool") {
            ForEach(WritingTool.allCases) { tool in
                Button { endColorEditing(); settings.select(tool); colorHex = settings.selectedColor } label: {
                    HStack {
                        Text(tool.title).foregroundStyle(Color.primary)
                        Spacer()
                        if settings.configuration.tool == tool { Image(systemName: "checkmark") }
                    }.frame(minHeight: 44)
                }
                .accessibilityIdentifier("writing-tool-" + tool.rawValue)
                .accessibilityValue(settings.configuration.tool == tool ? "Selected" : "")
            }
        }
    }

    private var inkSection: some View {
        Section("Ink") {
            NativeColorPickerRow(color: Binding(get: { settings.selectedColor }, set: {
                settings.selectedColor = $0; colorHex = settings.selectedColor
            }), onOpen: endColorEditing)
            .accessibilityIdentifier("writing-color-picker")
            LabeledContent("HEX Color") {
                TextField("#4C3AD6", text: $colorHex)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .focused($hexFocused).submitLabel(.done)
                    .onSubmit { applyColor() }
                    .accessibilityIdentifier("writing-color-hex")
            }
            Button("Apply Color", action: applyColor)
                .disabled(!validColor)
                .accessibilityIdentifier("writing-color-apply")
            if !validColor {
                Text("Enter a HEX color, such as #4C3AD6.").foregroundStyle(.secondary)
            }
            widthControl
            Picker("Line", selection: $settings.configuration.lineStyle) {
                Text("Solid").tag("solid"); Text("Dashed").tag("dashed"); Text("Dotted").tag("dotted")
            }.pickerStyle(.menu).accessibilityIdentifier("writing-line-style")
            Slider(value: $settings.configuration.stabilization, in: 0...1) { Text("Stabilization") }
                .accessibilityIdentifier("writing-stabilization")
            if settings.configuration.tool == .highlighter {
                Toggle("Straight Highlighting", isOn: $settings.configuration.straightHighlighter)
                    .accessibilityIdentifier("writing-straight-highlighter")
            }
        }
    }

    private var eraserSection: some View {
        Section("Eraser") {
            Picker("Style", selection: $settings.configuration.eraserStyle) {
                Text("Precision").tag("precision"); Text("Standard").tag("standard"); Text("Whole Stroke").tag("stroke")
            }.pickerStyle(.menu).accessibilityIdentifier("writing-eraser-style")
            if settings.configuration.eraserStyle == "precision" { widthControl }
            Toggle("Erase Pen", isOn: $settings.configuration.erasePen).accessibilityIdentifier("writing-erase-pen")
            Toggle("Erase Pencil", isOn: $settings.configuration.erasePencil).accessibilityIdentifier("writing-erase-pencil")
            Toggle("Erase Highlighter", isOn: $settings.configuration.eraseHighlighter).accessibilityIdentifier("writing-erase-highlighter")
            Toggle("Return to Previous Tool", isOn: $settings.configuration.autoDeselectEraser).accessibilityIdentifier("writing-eraser-return")
        }
    }

    private var favoritesSection: some View {
        Section("Favorites") {
            ForEach(settings.configuration.presets) { preset in
                Button { endColorEditing(); settings.use(preset); colorHex = settings.selectedColor } label: {
                    Label(preset.title, systemImage: "pencil.tip").foregroundStyle(Color.primary).frame(minHeight: 44)
                }.accessibilityIdentifier("writing-preset-" + preset.id.uuidString)
            }
            .onDelete { settings.configuration.presets.remove(atOffsets: $0) }
            .onMove { settings.configuration.presets.move(fromOffsets: $0, toOffset: $1) }
            Button("Save Current Tool") { settings.savePreset() }.disabled(!canInk || settings.configuration.presets.count >= 12)
                .accessibilityIdentifier("writing-preset-save")
        }
    }

    private var drawingSection: some View {
        Section("Drawing") {
            Toggle("Ruler", isOn: $settings.configuration.ruler).accessibilityIdentifier("writing-ruler")
            Toggle("Scribble to Erase", isOn: $settings.configuration.scratchToErase).accessibilityIdentifier("writing-scratch-erase")
            Toggle("Circle to Select", isOn: $settings.configuration.circleToSelect).accessibilityIdentifier("writing-circle-select")
            Button(clearTitle, role: .destructive) { confirmClear = true }.accessibilityIdentifier("writing-clear-page")
        }
    }

    private func applyColor() {
        guard validColor else { return }
        settings.selectedColor = colorHex
        endColorEditing()
    }

    private func endColorEditing() {
        hexFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var widthControl: some View {
        Stepper(value: Binding(get: { settings.selectedWidth }, set: { settings.selectedWidth = $0 }), in: 0.5...60, step: 0.5) {
            Text("Width \(settings.selectedWidth.formatted(.number.precision(.fractionLength(0...1)))) pt")
        }.accessibilityIdentifier("writing-width")
    }
}
