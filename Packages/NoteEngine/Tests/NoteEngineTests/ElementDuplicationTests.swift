import CoreGraphics
import Foundation
import Testing
@testable import NoteEngine

@Suite struct ElementDuplicationTests {
    @Test func copiedGroupRemapsInternalTargetsAndDetachesTargetsOutsideIt() throws {
        let target = PageElement(kind: .shape, frame: Rect(x: 10, y: 20, width: 80, height: 40),
            shape: ShapeContent(isLocked: true), isLocked: true)
        let external = UUID()
        let arrow = PageElement(kind: .shape, frame: Rect(x: 90, y: 28, width: 100, height: 24),
            shape: ShapeContent(type: .arrow,
                startAttachment: ShapeAttachment(elementID: target.id, x: 1, y: 0.5),
                endAttachment: ShapeAttachment(elementID: external, x: 0, y: 0.5)))
        let copies = ElementDuplication.copying([target, arrow], offset: CGPoint(x: 20, y: 30))
        #expect(Set(copies.map(\.id)).count == 2)
        #expect(Set(copies.map(\.id)).isDisjoint(with: [target.id, arrow.id]))
        #expect(copies[1].shape?.startAttachment?.elementID == copies[0].id)
        #expect(copies[1].shape?.startAttachment?.x == 1)
        #expect(copies[1].shape?.endAttachment == nil)
        #expect(copies[0].isLocked && copies[0].shape?.isLocked == true)
        #expect(copies[0].frame.x == target.frame.x + 20 && copies[0].frame.y == target.frame.y + 30)
        #expect(copies[0].frame.width == target.frame.width && copies[0].rotation == target.rotation)
        let unlocked = ElementDuplication.copying([target, arrow], unlocking: true)
        #expect(!unlocked[0].isLocked && unlocked[0].shape?.isLocked == false)
        #expect(arrow.shape?.startAttachment?.elementID == target.id && arrow.shape?.endAttachment?.elementID == external)
    }
}
