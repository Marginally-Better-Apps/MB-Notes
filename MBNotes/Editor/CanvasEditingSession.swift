import NoteEngine
import UIKit

/// Commands a document session can send to its canvas without owning UIKit views.
@MainActor
protocol NoteCanvasSession: AnyObject {
    func endTextEditing()
    func flushInk(notify: Bool)
    func shutDown()
    func apply()
    func reloadElements(page index: Int)
    func reloadInk(onPage pageID: UUID)
    func visibleCenter(onPage index: Int) -> CGPoint?
    func scroll(toPage index: Int, animated: Bool)
    func restoreFirstResponder()
    func suspendFirstResponder()
    func deleteSelection()
    func elementDuplicated(_ element: PageElement, pageID: UUID)
    func zoomToFit(animated: Bool)
    func showReplay(until date: Date?, recording: RecordingSummary?)
    func perform(_ command: CanvasEditingCommand)
}

extension NoteCanvasSession {
    func reloadInk(onPage pageID: UUID) {}
    func perform(_ command: CanvasEditingCommand) {}
    func flushInk() { flushInk(notify: true) }
    func scroll(toPage index: Int) { scroll(toPage: index, animated: true) }
}

@MainActor
protocol WhiteboardCanvasSession: AnyObject {
    var worldViewport: CGRect { get }
    func endTextEditing()
    func suspendFirstResponder()
    func restoreFirstResponder()
    @discardableResult func flush() -> Bool
    func shutDown()
    func rememberViewport()
    func move(to center: CGPoint)
    func historyDidChange()
    func clearVisibleArea()
    func perform(_ command: CanvasEditingCommand)
}

extension WhiteboardCanvasSession {
    func suspendFirstResponder() { endTextEditing() }
    func restoreFirstResponder() {}
    func clearVisibleArea() {}
    func perform(_ command: CanvasEditingCommand) {}
}
