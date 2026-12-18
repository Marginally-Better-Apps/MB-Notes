import SwiftUI
import UIKit

/// Keeps history controls mounted while document observations update the header.
struct EditorHistoryControls: UIViewRepresentable {
    var canUndo: Bool
    var canRedo: Bool
    var undoLabel: String = "Undo"
    var redoLabel: String = "Redo"
    var identifierPrefix: String
    var onUndo: () -> Void
    var onRedo: () -> Void

    final class Coordinator {
        var onUndo: () -> Void
        var onRedo: () -> Void

        init(onUndo: @escaping () -> Void, onRedo: @escaping () -> Void) {
            self.onUndo = onUndo
            self.onRedo = onRedo
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onUndo: onUndo, onRedo: onRedo) }

    func makeUIView(context: Context) -> EditorHistoryButtonsView {
        EditorHistoryButtonsView(coordinator: context.coordinator)
    }

    func updateUIView(_ view: EditorHistoryButtonsView, context: Context) {
        context.coordinator.onUndo = onUndo
        context.coordinator.onRedo = onRedo
        view.update(canUndo: canUndo, canRedo: canRedo, undoLabel: undoLabel,
                    redoLabel: redoLabel, identifierPrefix: identifierPrefix)
    }
}

@MainActor
final class EditorHistoryButtonsView: UIView {
    let undoButton: UIButton
    let redoButton: UIButton
    private let coordinator: EditorHistoryControls.Coordinator

    init(coordinator: EditorHistoryControls.Coordinator) {
        self.coordinator = coordinator
        undoButton = UIButton(type: .system, primaryAction: UIAction { [weak coordinator] _ in
            coordinator?.onUndo()
        })
        redoButton = UIButton(type: .system, primaryAction: UIAction { [weak coordinator] _ in
            coordinator?.onRedo()
        })
        super.init(frame: .zero)
        isAccessibilityElement = false
        let symbols = ["arrow.uturn.backward", "arrow.uturn.forward"]
        for (button, symbol) in zip([undoButton, redoButton], symbols) {
            button.setImage(UIImage(systemName: symbol), for: .normal)
            button.setPreferredSymbolConfiguration(.init(pointSize: 17, weight: .regular), forImageIn: .normal)
            addSubview(button)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var intrinsicContentSize: CGSize { CGSize(width: 88, height: 44) }

    override func layoutSubviews() {
        super.layoutSubviews()
        undoButton.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        redoButton.frame = CGRect(x: 44, y: 0, width: 44, height: 44)
    }

    func update(canUndo: Bool, canRedo: Bool, undoLabel: String, redoLabel: String,
                identifierPrefix: String) {
        update(undoButton, enabled: canUndo, label: undoLabel, identifier: identifierPrefix + "undo")
        update(redoButton, enabled: canRedo, label: redoLabel, identifier: identifierPrefix + "redo")
    }

    private func update(_ button: UIButton, enabled: Bool, label: String, identifier: String) {
        if button.isEnabled != enabled { button.isEnabled = enabled }
        if button.accessibilityLabel != label { button.accessibilityLabel = label }
        if button.accessibilityIdentifier != identifier { button.accessibilityIdentifier = identifier }
        let color: UIColor = enabled ? .label : .secondaryLabel
        if button.tintColor != color { button.tintColor = color }
    }
}
