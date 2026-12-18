import SwiftUI
import UIKit

/// A native menu control owns the entire folder title's 44-point touch area.
struct LibraryFolderTitleButton: UIViewRepresentable {
    let title: String
    let maximumWidth: CGFloat
    var rename: () -> Void
    var customize: () -> Void
    var move: () -> Void
    var delete: () -> Void
    @Environment(\.theme) private var theme

    func makeUIView(context: Context) -> FolderTitleButton {
        let button = FolderTitleButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "Folder Actions"
        button.accessibilityIdentifier = "library-folder-actions"
        button.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (button: FolderTitleButton, _: UITraitCollection) in
            button.updateTitleFont()
        }
        return button
    }

    func updateUIView(_ button: FolderTitleButton, context: Context) {
        button.maximumWidth = maximumWidth
        let tint = UIColor(theme.accent)
        var configuration = UIButton.Configuration.plain()
        configuration.title = title
        configuration.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12))
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 5
        configuration.contentInsets = .zero
        configuration.baseForegroundColor = tint
        configuration.titleLineBreakMode = .byTruncatingMiddle
        button.configuration = configuration
        button.updateTitleFont()
        button.titleLabel?.numberOfLines = 1
        button.tintColor = tint
        button.accessibilityValue = title
        button.menu = UIMenu(children: [
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Rename", image: UIImage(systemName: "pencil")) { _ in rename() },
                UIAction(title: "Customize…", image: UIImage(systemName: "paintpalette")) { _ in customize() },
                UIAction(title: "Move…", image: UIImage(systemName: "folder")) { _ in move() },
            ]),
            UIAction(title: "Delete Folder", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in delete() },
        ])
        button.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: FolderTitleButton, context: Context) -> CGSize? {
        let natural = uiView.intrinsicContentSize
        return CGSize(width: max(44, min(natural.width, proposal.width ?? natural.width)), height: 44)
    }
}

final class FolderTitleButton: UIButton {
    var maximumWidth: CGFloat = 200
    private var lastTraceFrame = CGRect.null
    private var lastTraceTitle: String?
    private var traceScheduled = false
    private var capturesInteraction: Bool {
        Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES"
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: min(maximumWidth, max(44, super.intrinsicContentSize.width)), height: 44)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: max(44, min(intrinsicContentSize.width, size.width)), height: 44)
    }

    func updateTitleFont() {
        guard var configuration else { return }
        // Keep the compact navigation title legible within its physical 44-point control.
        let font = UIFontMetrics(forTextStyle: .headline).scaledFont(
            for: .systemFont(ofSize: 17, weight: .semibold),
            maximumPointSize: 22, compatibleWith: traitCollection)
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = font
            return attributes
        }
        self.configuration = configuration
        titleLabel?.numberOfLines = 1
        invalidateIntrinsicContentSize()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard capturesInteraction, !traceScheduled, let window, bounds.width > 0, bounds.height > 0 else { return }
        let frame = convert(bounds, to: window)
        guard frame != lastTraceFrame || configuration?.title != lastTraceTitle else { return }
        traceScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.traceScheduled = false
            guard let window = self.window, self.bounds.width > 0, self.bounds.height > 0 else { return }
            let frame = self.convert(self.bounds, to: window)
            guard frame != self.lastTraceFrame || self.configuration?.title != self.lastTraceTitle else { return }
            self.lastTraceFrame = frame
            self.lastTraceTitle = self.configuration?.title
            self.traceHitRoutes(in: window)
        }
    }

    private func traceHitRoutes(in window: UIWindow) {
        for (name, point) in [
            ("center", CGPoint(x: bounds.midX, y: bounds.midY)),
            ("bottom-edge", CGPoint(x: bounds.midX, y: bounds.height * 0.98)),
        ] {
            let windowPoint = convert(point, to: window)
            let hit = window.hitTest(windowPoint, with: nil)
            let reachesButton = hit === self || hit?.isDescendant(of: self) == true
            print("[Library interaction] Folder Actions \(name) bounds=\(bounds) windowPoint=\(windowPoint) reachesButton=\(reachesButton) hit=\(hit.map { String(describing: type(of: $0)) } ?? "none")")
            var view: UIView? = self
            var ancestors: [String] = []
            while let current = view {
                let local = current.convert(windowPoint, from: window)
                ancestors.append("\(String(describing: type(of: current))) frame=\(current.convert(current.bounds, to: window)) contains=\(current.bounds.contains(local))")
                view = current.superview
            }
            print("[Library interaction] Folder Actions \(name) ancestry: \(ancestors.joined(separator: " -> "))")
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        traceTouches("began", touches: touches)
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        traceTouches("ended", touches: touches)
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        traceTouches("cancelled", touches: touches)
        super.touchesCancelled(touches, with: event)
    }

    private func traceTouches(_ phase: String, touches: Set<UITouch>) {
        guard capturesInteraction, let touch = touches.first else { return }
        print("[Library interaction] Folder Actions touch \(phase) point=\(touch.location(in: self)) bounds=\(bounds)")
    }
}
