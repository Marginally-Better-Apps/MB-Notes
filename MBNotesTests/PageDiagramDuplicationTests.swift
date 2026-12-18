import NoteEngine
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct PageDiagramDuplicationTests {
    @Test func copiedPageConnectionsFollowNewMovedAndResizedTargetsThroughHistoryAndRestart() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("page-diagram-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: url) }
        let source = PageElement(kind: .shape, frame: Rect(x: 40, y: 100, width: 100, height: 60), shape: ShapeContent(label: "Source"))
        let destination = PageElement(kind: .shape, frame: Rect(x: 320, y: 100, width: 100, height: 60), shape: ShapeContent(label: "Destination"))
        let arrow = PageElement(kind: .shape, frame: Rect(x: 140, y: 118, width: 180, height: 24),
            shape: ShapeContent(type: .arrow,
                startAttachment: ShapeAttachment(elementID: source.id, x: 1, y: 0.5),
                endAttachment: ShapeAttachment(elementID: destination.id, x: 0, y: 0.5)))
        let elements = ShapeGeometry.resolvingConnections(in: [source, destination, arrow])
        let paper = PaperRef(template: .blankPaper)
        let package = try NotePackage.create(at: url, manifest: NoteManifest(title: "Copied diagram", kind: .note,
            accentColor: "#4C3AD6", defaultPaper: paper, pages: [PageSpec(size: .letter, paper: paper, elements: elements)]))
        let model = try EditorModel(package: package, catalog: .empty)
        defer { model.close() }
        let original = model.manifest.pages[0]
        model.duplicatePage(0)
        #expect(model.manifest.pages.count == 2)
        let copy = model.manifest.pages[1]
        #expect(copy.id != original.id)
        #expect(Set(copy.elements.map(\.id)).isDisjoint(with: elements.map(\.id)))
        #expect(copy.elements[2].shape?.startAttachment?.elementID == copy.elements[0].id)
        #expect(copy.elements[2].shape?.endAttachment?.elementID == copy.elements[1].id)
        var moved = copy.elements[0]; moved.frame.x -= 25
        model.updateElement(moved, onPage: copy.id)
        try expectConnections(model.manifest.pages[1])
        #expect(model.manifest.pages[0] == original)
        let movedPage = model.manifest.pages[1]
        var resized = moved; resized.frame.width += 30
        model.updateElement(resized, onPage: copy.id)
        let resizedPage = model.manifest.pages[1]
        try expectConnections(resizedPage)
        #expect(resizedPage.elements[2].frame != movedPage.elements[2].frame)
        #expect(model.manifest.pages[0] == original)
        model.undo()
        #expect(model.manifest.pages[1] == movedPage)
        model.redo()
        #expect(model.manifest.pages[1] == resizedPage)
        model.close()
        let reopened = try EditorModel(package: package, catalog: .empty)
        defer { reopened.close() }
        #expect(reopened.manifest.pages[0] == original && reopened.manifest.pages[1] == resizedPage)
        try expectConnections(reopened.manifest.pages[1])
        #expect(try package.readManifest().pages[1] == resizedPage)
        reopened.undo()
        #expect(reopened.manifest.pages[1] == movedPage)
        reopened.undo()
        #expect(reopened.manifest.pages[1] == copy)
        reopened.undo()
        #expect(reopened.manifest.pages == [original])
        reopened.redo(); reopened.redo(); reopened.redo()
        #expect(reopened.manifest.pages[0] == original && reopened.manifest.pages[1] == resizedPage)
        try expectConnections(reopened.manifest.pages[1])
    }

    private func expectConnections(_ page: PageSpec) throws {
        let arrow = try #require(page.elements.first { $0.shape?.type == .arrow })
        let start = try #require(arrow.shape?.startAttachment)
        let end = try #require(arrow.shape?.endAttachment)
        let startPoint = try #require(ShapeGeometry.attachmentPoint(start, elements: page.elements))
        let endPoint = try #require(ShapeGeometry.attachmentPoint(end, elements: page.elements))
        let center = CGPoint(x: arrow.frame.x + arrow.frame.width / 2, y: arrow.frame.y + arrow.frame.height / 2)
        let half = (arrow.frame.width - (arrow.shape?.lineWidth ?? 2)) / 2
        #expect(abs(center.x - cos(arrow.rotation) * half - startPoint.x) < 0.001)
        #expect(abs(center.y - sin(arrow.rotation) * half - startPoint.y) < 0.001)
        #expect(abs(center.x + cos(arrow.rotation) * half - endPoint.x) < 0.001)
        #expect(abs(center.y + sin(arrow.rotation) * half - endPoint.y) < 0.001)
    }
}
