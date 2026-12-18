import NoteEngine
import UIKit

extension EditorModel {
    func insertShape(_ content: ShapeContent) {
        guard let page = manifest.pages[safe: currentPageIndex] else { return }
        let center = canvas?.visibleCenter(onPage: currentPageIndex) ?? CGPoint(x: page.size.width / 2, y: page.size.height / 2)
        let frame = CanvasObjectInsertion.frame(around: center, tape: false)
        let element = PageElement(kind: .shape, frame: frame, shape: content)
        addElement(element, toPage: currentPageIndex)
        mode = .select; selection = ElementSelection(pageID: page.id, elementID: element.id)
    }

    func insertTape(_ content: TapeContent) {
        guard let page = manifest.pages[safe: currentPageIndex] else { return }
        let center = canvas?.visibleCenter(onPage: currentPageIndex) ?? CGPoint(x: page.size.width / 2, y: page.size.height / 2)
        let element = PageElement(kind: .tape, frame: CanvasObjectInsertion.frame(around: center, tape: true), tape: content)
        addElement(element, toPage: currentPageIndex)
        mode = .select; selection = ElementSelection(pageID: page.id, elementID: element.id)
    }
}

extension WhiteboardModel {
    func insertShape(_ content: ShapeContent) {
        let center = insertionCenter
        addElement(PageElement(kind: .shape, frame: CanvasObjectInsertion.frame(around: center, tape: false), shape: content))
    }
    func insertTape(_ content: TapeContent) {
        let center = insertionCenter
        addElement(PageElement(kind: .tape, frame: CanvasObjectInsertion.frame(around: center, tape: true), tape: content))
    }
    private var insertionCenter: CGPoint {
        if let viewport = controller?.worldViewport { return CGPoint(x: viewport.midX, y: viewport.midY) }
        return CGPoint(x: spec.center.x, y: spec.center.y)
    }
}

enum CanvasObjectInsertion {
    static func frame(around center: CGPoint, tape: Bool) -> Rect {
        Rect(x: center.x - 100, y: center.y - (tape ? 20 : 70), width: 200, height: tape ? 40 : 140)
    }
}
