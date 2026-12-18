import Observation
import Foundation

/// Owns the native undo stack and its observation lifetime. Durable snapshots live in the history store.
@MainActor
@Observable
final class NoteUndoController {
    let manager = UndoManager()
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var undoTitle = ""
    private(set) var redoTitle = ""
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        manager.groupsByEvent = false
        manager.levelsOfUndo = 100
        let center = NotificationCenter.default
        // Reading canRedo posts a checkpoint. Observing it would refresh recursively.
        for name in [NSNotification.Name.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            observers.append(center.addObserver(forName: name, object: manager, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    func refresh() {
        canUndo = manager.canUndo
        canRedo = manager.canRedo
        undoTitle = manager.undoActionName
        redoTitle = manager.redoActionName
    }

    func undo() -> String? {
        guard manager.canUndo else { return nil }
        let name = manager.undoActionName
        manager.undo()
        refresh()
        return name
    }

    func redo() -> String? {
        guard manager.canRedo else { return nil }
        let name = manager.redoActionName
        manager.redo()
        refresh()
        return name
    }

    /// Explicit groups keep consecutive strokes separate, even in one run-loop turn.
    func register<Target: AnyObject>(_ name: String, target: Target, action: @escaping (Target) -> Void) {
        let needsGroup = manager.groupingLevel == 0
        if needsGroup { manager.beginUndoGrouping() }
        manager.registerUndo(withTarget: target, handler: action)
        manager.setActionName(name)
        if needsGroup { manager.endUndoGrouping() }
        refresh()
    }

    func close() {
        manager.removeAllActions()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        refresh()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }
}
