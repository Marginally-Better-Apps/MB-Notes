import UIKit

/// Owns the timed page-add affordance and permits one completion per drag.
@MainActor
final class EndPullCoordinator {
    let badge = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let indicator = PageAddIndicator()
    private var task: Task<Void, Never>?
    private var isActive = false
    private(set) var hasAddedPage = false

    init() {
        badge.layer.cornerRadius = 24
        badge.clipsToBounds = true
        badge.isHidden = true
        badge.isUserInteractionEnabled = false
        badge.contentView.addSubview(indicator)
    }

    func beginDrag() {
        hasAddedPage = false
        cancel()
    }

    func update(eligible: Bool, frame: CGRect, completion: @escaping @MainActor () -> Void) {
        guard eligible, !hasAddedPage else { cancel(); return }
        guard !isActive else { return }
        isActive = true
        badge.frame = frame
        indicator.frame = badge.bounds
        indicator.progress = 0
        badge.isHidden = false
        task = Task { [weak self] in
            let began = CACurrentMediaTime()
            while CACurrentMediaTime() - began < 0.5 {
                guard !Task.isCancelled, let self, self.isActive else { return }
                self.indicator.progress = (CACurrentMediaTime() - began) / 0.5
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled, let self, self.isActive else { return }
            self.hasAddedPage = true
            self.cancel()
            completion()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        isActive = false
        badge.isHidden = true
    }
}
