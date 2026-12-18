import NoteEngine
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct EditorTeardownTests {
    private func descendants(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    @Test(arguments: [false, true])
    func dismantlingAnActiveTextEditorSavesItsLastEditAndClosesOnlyOnce(whiteboard: Bool) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("teardown-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        let manifest = whiteboard ? NoteFactory.whiteboard(title: "Teardown", accentColor: "#8056F6")
            : NoteManifest(title: "Teardown", kind: .note, accentColor: "#4C3AD6", defaultPaper: paper,
                           pages: [PageSpec(size: .letter, paper: paper)])
        let package = try NotePackage.create(at: url, manifest: manifest)
        defer { try? FileManager.default.removeItem(at: url) }
        let original = "Before teardown"
        let expected = original + " freshly typed"
        let element = PageElement.text(original, frame: Rect(x: 40, y: 40, width: 280, height: 50))
        let note: EditorModel? = try (whiteboard ? nil : EditorModel(package: package, catalog: .empty))
        let board: WhiteboardModel? = try (whiteboard ? WhiteboardModel(package: package) : nil)
        let controller: UIViewController
        if let note {
            note.addElement(element, toPage: 0)
            note.mode = .text
            let canvas = NoteCanvasController(model: note)
            note.canvas = canvas
            controller = canvas
            note.save()
        } else {
            let board = try #require(board)
            board.addElement(element)
            board.mode = .text
            controller = WhiteboardCanvasController(model: board)
            board.save()
        }
        let previousKey = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window: UIWindow
        if let scene = previousKey?.windowScene { window = UIWindow(windowScene: scene) }
        else { window = UIWindow(frame: CGRect(x: 0, y: 0, width: 430, height: 800)) }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
        defer {
            note?.close()
            board?.close()
            window.isHidden = true
            previousKey?.makeKey()
        }
        let text = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        #expect(text.delegate is TextElementView)
        text.isEditable = true
        text.isUserInteractionEnabled = true
        #expect(text.becomeFirstResponder())
        #expect(text.isFirstResponder)
        text.selectedRange = NSRange(location: text.text.utf16.count, length: 0)
        text.insertText(" freshly typed")
        #expect(text.text == expected)
        #expect((note?.manifest.pages[0].elements.first?.text?.string
                 ?? board?.spec.elements.first?.text?.string) == expected)
        let before = try package.readManifest()
        #expect((whiteboard ? before.whiteboard?.elements.first?.text?.string
                 : before.pages[0].elements.first?.text?.string) == original,
                "the test must dismantle before the typing autosave fires")
        if let canvas = controller as? NoteCanvasController {
            NoteCanvasRepresentable.dismantleUIViewController(canvas, coordinator: ())
        } else {
            let canvas = try #require(controller as? WhiteboardCanvasController)
            WhiteboardCanvasRepresentable.dismantleUIViewController(canvas, coordinator: ())
        }
        #expect(!text.isFirstResponder)
        let saved = try package.readManifest()
        #expect((whiteboard ? saved.whiteboard?.elements.first?.text?.string
                 : saved.pages[0].elements.first?.text?.string) == expected)
        let manifestURL = package.url.appendingPathComponent(NotePackage.manifestName)
        let once = try Data(contentsOf: manifestURL)
        note?.close()
        board?.close()
        #expect(try Data(contentsOf: manifestURL) == once,
                "the Back action and representable teardown must close the session once")
        if whiteboard {
            let reopened = try WhiteboardModel(package: package)
            #expect(reopened.spec.elements.first?.text?.string == expected)
            reopened.undo()
            #expect(reopened.spec.elements.first?.text?.string == original)
            reopened.close()
        } else {
            let reopened = try EditorModel(package: package, catalog: .empty)
            #expect(reopened.manifest.pages[0].elements.first?.text?.string == expected)
            reopened.undo()
            #expect(reopened.manifest.pages[0].elements.first?.text?.string == original)
            reopened.close()
        }
    }
}
