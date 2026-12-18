import NoteEngine
import UIKit

/// Both paged notes and infinite boards use the same text and art interactions.
@MainActor
protocol ElementEditingController: AnyObject {
    func select(_ view: ElementView?)
    func elementChanged(_ element: PageElement, pageID: UUID, undoable: Bool)
    func elementDeleted(_ id: UUID, pageID: UUID)
    func elementDuplicated(_ element: PageElement, pageID: UUID)
    func arrangeElement(_ id: UUID, pageID: UUID, front: Bool)
    func applyTextStyle(color: String, to id: UUID, pageID: UUID)
    func originalElement(_ id: UUID, pageID: UUID) -> PageElement?
    func commitTextEdit(before: PageElement, after: PageElement?, pageID: UUID)
    func textStyleChanged(_ text: TextContent)
    func textEditingBegan(_ view: TextElementView)
    func textEditingEnded()
    func endTextEditing()
    func finishTextEditing()
    func scrollToVisible(rect: CGRect, onPage pageID: UUID)
}

extension ElementEditingController {
    func elementChanged(_ element: PageElement, pageID: UUID) { elementChanged(element, pageID: pageID, undoable: true) }
}

extension NoteCanvasController: ElementEditingController {
    func originalElement(_ id: UUID, pageID: UUID) -> PageElement? {
        model.manifest.pages.first { $0.id == pageID }?.elements.first { $0.id == id }
    }
    func arrangeElement(_ id: UUID, pageID: UUID, front: Bool) {
        if front { model.bringToFront(id, onPage: pageID) }
        else { model.sendToBack(id, onPage: pageID) }
    }
    func finishTextEditing() { endTextEditing(); model.mode = .view }
}
