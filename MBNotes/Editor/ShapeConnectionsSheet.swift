import NoteEngine
import SwiftUI

struct ShapeConnectionsSheet: View {
    let element: PageElement
    let elements: [PageElement]
    let onApply: (ShapeContent) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var startID: UUID?
    @State private var endID: UUID?
    @State private var startEdge: ConnectionEdge
    @State private var endEdge: ConnectionEdge

    init(element: PageElement, elements: [PageElement], onApply: @escaping (ShapeContent) -> Void) {
        self.element = element
        self.elements = elements
        self.onApply = onApply
        _startID = State(initialValue: element.shape?.startAttachment?.elementID)
        _endID = State(initialValue: element.shape?.endAttachment?.elementID)
        _startEdge = State(initialValue: ConnectionEdge.matching(element.shape?.startAttachment, fallback: .right))
        _endEdge = State(initialValue: ConnectionEdge.matching(element.shape?.endAttachment, fallback: .left))
    }

    private var targets: [PageElement] {
        elements.filter { $0.id != element.id && $0.shape?.type.isClosed == true }
    }

    var body: some View {
        NavigationStack {
            Form {
                endpoint("Start", id: $startID, edge: $startEdge, prefix: "start")
                endpoint("End", id: $endID, edge: $endEdge, prefix: "end")
                if targets.isEmpty {
                    Section { Text("Add a closed shape to connect this line or arrow. Connections follow its movement and size.") }
                }
            }
            .navigationTitle("Connections")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("shape-connections-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard var shape = element.shape else { return }
                        shape.startAttachment = startID.map { startEdge.attachment(to: $0) }
                        shape.endAttachment = endID.map { endEdge.attachment(to: $0) }
                        onApply(shape)
                        dismiss()
                    }
                    .disabled(element.shape?.type.isClosed != false)
                    .accessibilityIdentifier("shape-connections-apply")
                }
            }
        }
    }

    private func endpoint(_ title: String, id: Binding<UUID?>, edge: Binding<ConnectionEdge>, prefix: String) -> some View {
        Section(title) {
            Picker("Shape", selection: id) {
                Text("Not Connected").tag(Optional<UUID>.none)
                ForEach(Array(targets.enumerated()), id: \.element.id) { index, target in
                    let label = target.shape?.label.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    Text("\(index + 1). \(label.isEmpty ? target.shape?.type.rawValue.capitalized ?? "Shape" : label)")
                        .tag(Optional(target.id))
                }
            }
            .accessibilityIdentifier("shape-connection-" + prefix + "-target")
            if id.wrappedValue != nil {
                Picker("Edge", selection: edge) {
                    ForEach(ConnectionEdge.allCases, id: \.self) { value in Text(value.rawValue.capitalized).tag(value) }
                }
                .accessibilityIdentifier("shape-connection-" + prefix + "-edge")
            }
        }
    }
}

private enum ConnectionEdge: String, CaseIterable {
    case top, right, bottom, left
    var point: (Double, Double) {
        switch self {
        case .top: (0.5, 0)
        case .right: (1, 0.5)
        case .bottom: (0.5, 1)
        case .left: (0, 0.5)
        }
    }
    func attachment(to id: UUID) -> ShapeAttachment { ShapeAttachment(elementID: id, x: point.0, y: point.1) }
    static func matching(_ attachment: ShapeAttachment?, fallback: Self) -> Self {
        guard let attachment else { return fallback }
        return allCases.min { lhs, rhs in
            hypot(lhs.point.0 - attachment.x, lhs.point.1 - attachment.y)
                < hypot(rhs.point.0 - attachment.x, rhs.point.1 - attachment.y)
        } ?? fallback
    }
}
