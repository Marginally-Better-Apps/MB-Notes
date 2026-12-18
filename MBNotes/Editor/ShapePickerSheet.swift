import NoteEngine
import SwiftUI

struct ShapePickerSheet: View {
    let onInsert: (ShapeContent) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var content = ShapeContent()

    var body: some View {
        NavigationStack {
            Form { ShapeStyleFields(content: $content) }
                .navigationTitle("Add Shape")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.accessibilityIdentifier("shape-picker-cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add") { onInsert(content); dismiss() }
                            .accessibilityIdentifier("shape-picker-add")
                    }
                }
        }
    }
}

struct ShapeStyleSheet: View {
    let onSave: (ShapeContent) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var content: ShapeContent

    init(content: ShapeContent, onSave: @escaping (ShapeContent) -> Void) {
        _content = State(initialValue: content)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form { ShapeStyleFields(content: $content) }
                .navigationTitle("Shape Style")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.accessibilityIdentifier("shape-style-cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { onSave(content); dismiss() }
                            .accessibilityIdentifier("shape-style-done")
                    }
                }
        }
    }
}

private struct ShapeStyleFields: View {
    @Binding var content: ShapeContent

    var body: some View {
        Section("Shape") {
            Picker("Type", selection: $content.type) {
                ForEach(ShapeType.allCases, id: \.self) { type in
                    Text(type.rawValue.capitalized).tag(type)
                }
            }
            .accessibilityIdentifier("shape-type-picker")
            ShapePreview(content: content)
                .frame(height: 100)
                .accessibilityHidden(true)
        }
        Section("Border") {
            NativeColorPickerRow(color: colorBinding(\ShapeContent.strokeColor))
                .accessibilityIdentifier("shape-border-color")
            Stepper("Width: \(content.lineWidth.formatted(.number.precision(.fractionLength(0...1)))) pt",
                    value: $content.lineWidth, in: 0.5...12, step: 0.5)
                .accessibilityIdentifier("shape-border-width")
            Picker("Pattern", selection: $content.dash) {
                ForEach(ShapeDash.allCases, id: \.self) { pattern in
                    Text(pattern.rawValue.capitalized).tag(pattern)
                }
            }
            .accessibilityIdentifier("shape-border-pattern")
        }
        if content.type.isClosed {
            Section("Fill") {
                Toggle("Fill Shape", isOn: Binding(get: { content.fillColor != nil }, set: {
                    content.fillColor = $0 ? (content.fillColor ?? BrandPalette.peach) : nil
                }))
                .accessibilityIdentifier("shape-fill-toggle")
                if content.fillColor != nil {
                    NativeColorPickerRow(color: Binding(get: { content.fillColor ?? BrandPalette.peach },
                        set: { content.fillColor = $0 }))
                        .accessibilityIdentifier("shape-fill-color")
                }
            }
        }
        Section("Label") {
            TextField("Text", text: $content.label, axis: .vertical)
                .accessibilityIdentifier("shape-label-field")
            if !content.label.isEmpty {
                NativeColorPickerRow(color: colorBinding(\ShapeContent.labelColor))
                    .accessibilityIdentifier("shape-label-color")
                Stepper("Size: \(Int(content.labelSize)) pt", value: $content.labelSize, in: 8...72, step: 1)
                    .accessibilityIdentifier("shape-label-size")
            }
        }
    }

    private func colorBinding(_ path: WritableKeyPath<ShapeContent, String>) -> Binding<String> {
        Binding(get: { content[keyPath: path] }, set: { content[keyPath: path] = $0 })
    }
}

private struct ShapePreview: View {
    let content: ShapeContent
    var body: some View {
        Canvas { context, size in
            let rect = CGRect(x: 20, y: 8, width: max(0, size.width - 40), height: max(0, size.height - 16))
            let path = Path(ShapeGeometry.path(for: content.type, in: rect))
            if content.type.isClosed, let fill = content.fillColor { context.fill(path, with: .color(Color(hex: fill))) }
            context.stroke(path, with: .color(Color(hex: content.strokeColor)),
                style: StrokeStyle(lineWidth: content.lineWidth, lineCap: .round, lineJoin: .round,
                    dash: content.dash.lengths(lineWidth: content.lineWidth).map { CGFloat($0) }))
            context.draw(Text(content.label).font(.system(size: content.labelSize)).foregroundStyle(Color(hex: content.labelColor)),
                         at: CGPoint(x: size.width / 2, y: size.height / 2))
        }
    }
}
