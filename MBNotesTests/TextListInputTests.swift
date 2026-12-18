import NoteEngine
import Testing
import UIKit
@testable import MBNotes

@MainActor @Suite struct TextListInputTests {
    @Test(arguments: [false, true])
    func publishedTextGeometrySurvivesResizeRecolorHistoryAndNativeReopening(board: Bool) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("text-published-frame-\(UUID().uuidString).mbnote")
        let paper = PaperRef(template: .blankPaper)
        var manifest = NoteManifest(title: "Published text geometry", kind: board ? .whiteboard : .note,
                                    accentColor: "#4C3AD6", defaultPaper: paper)
        if !board { manifest.pages = [PageSpec(size: .letter, paper: paper)] }
        let package = try NotePackage.create(at: root, manifest: manifest)
        let original = PageElement.text("First line\nSecond line", frame: Rect(x: 100, y: 100, width: 240, height: 120))
        let note: EditorModel?
        let whiteboard: WhiteboardModel?
        if board { note = nil; whiteboard = try WhiteboardModel(package: package) }
        else { note = try EditorModel(package: package, catalog: .empty); whiteboard = nil }
        defer {
            note?.close(); whiteboard?.close()
            try? FileManager.default.removeItem(at: root)
        }
        if let note { note.addElement(original, toPage: 0); note.mode = .view }
        if let whiteboard { whiteboard.addElement(original); whiteboard.mode = .view }
        let noteController = note.map { NoteCanvasController(model: $0) }
        let boardController = whiteboard.map { WhiteboardCanvasController(model: $0) }
        note?.canvas = noteController
        let controller = try #require((noteController as UIViewController?) ?? (boardController as UIViewController?))
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded()
        func apply() { noteController?.apply(); boardController?.apply() }
        func stored() -> PageElement? { note?.manifest.pages.first?.elements.first ?? whiteboard?.spec.elements.first }
        func edit(_ element: PageElement) {
            if let note { note.updateElement(element, onPage: note.manifest.pages[0].id) }
            whiteboard?.updateElement(element)
            apply()
        }
        func verifyNativeFrame(_ expected: PageElement) throws {
            let input = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
                .first { $0.accessibilityIdentifier == "note-text-editor" })
            let host = try #require(input.delegate as? TextElementView)
            #expect(host.element.frame.width == expected.frame.width)
            #expect(host.element.frame.height == expected.frame.height,
                    "Native rendering must retain the authoritative text box height, not refit it")
            #expect(host.bounds.size == CGSize(width: expected.frame.width, height: expected.frame.height))
            #expect(input.text == expected.text?.string)
        }
        apply()
        try verifyNativeFrame(original)
        var resized = original
        resized.frame.width *= 1.25; resized.frame.height *= 1.25
        edit(resized)
        #expect(stored() == resized)
        try verifyNativeFrame(resized)
        var colored = resized; colored.text?.color = "#F76CA0"
        edit(colored)
        try verifyNativeFrame(colored)
        note?.undo(); whiteboard?.undo(); apply()
        #expect(stored() == resized); try verifyNativeFrame(resized)
        note?.undo(); whiteboard?.undo(); apply()
        #expect(stored() == original); try verifyNativeFrame(original)
        note?.redo(); whiteboard?.redo(); apply()
        try verifyNativeFrame(resized)
        note?.redo(); whiteboard?.redo(); apply()
        #expect(stored() == colored); try verifyNativeFrame(colored)
        note?.close(); whiteboard?.close()
        let saved: PageElement
        let reopenedController: UIViewController
        var reopenedNote: EditorModel?
        var reopenedBoard: WhiteboardModel?
        defer { reopenedNote?.close(); reopenedBoard?.close() }
        if board {
            let reopened = try WhiteboardModel(package: package)
            reopenedBoard = reopened
            saved = try #require(reopened.spec.elements.first)
            reopened.mode = .view
            reopenedController = WhiteboardCanvasController(model: reopened)
        } else {
            let reopened = try EditorModel(package: package, catalog: .empty)
            reopenedNote = reopened
            saved = try #require(reopened.manifest.pages.first?.elements.first)
            reopened.mode = .view
            reopenedController = NoteCanvasController(model: reopened)
        }
        #expect(saved == colored)
        reopenedController.loadViewIfNeeded()
        reopenedController.view.frame = controller.view.frame
        reopenedController.view.setNeedsLayout(); reopenedController.view.layoutIfNeeded()
        let reopenedInput = try #require(descendants(of: reopenedController.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        let reopenedHost = try #require(reopenedInput.delegate as? TextElementView)
        #expect(reopenedHost.element.frame.width == colored.frame.width)
        #expect(reopenedHost.element.frame.height == colored.frame.height)
        #expect(reopenedInput.text == colored.text?.string)
    }

    @Test(arguments: [TextListStyle.bullets, .numbered])
    func boardReturnDelegatePublishesGrowingListBeforeCaretScrollAndSurvivesReopening(style: TextListStyle) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-list-return-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root, manifest: NoteManifest(title: "Native list Return",
            kind: .whiteboard, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper)))
        let board = try WhiteboardModel(package: package)
        var content = TextContent(string: "Milk").applyingListStyle(style)
        let initial = content.string
        let expected = initial + "\n" + style.marker(number: 2)
        let element = PageElement.text(initial, frame: Rect(x: -100, y: 270, width: 280, height: 34), style: content)
        board.addElement(element)
        board.mode = .text
        let controller = WhiteboardCanvasController(model: board)
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window: UIWindow
        if let scene = previous?.windowScene { window = UIWindow(windowScene: scene) }
        else { window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667)) }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded(); controller.apply()
        defer {
            WhiteboardCanvasRepresentable.dismantleUIViewController(controller, coordinator: ())
            board.close(); window.isHidden = true; previous?.makeKey()
        }
        let text = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        let host = try #require(text.delegate as? TextElementView)
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: initial.utf16.count, length: 0)
        let heightBeforeReturn = host.element.frame.height
        // Programmatic insertText does not perform the keyboard's delegate preflight.
        // Exercise that actual delegate contract here; XCUITest taps the real Return key.
        let permitsNativeInsertion = host.textView(text, shouldChangeTextIn: text.selectedRange, replacementText: "\n")
        try #require(!permitsNativeInsertion, "List continuation must handle Return before UIKit inserts a plain newline")
        #expect(text.text == expected, "The actual Return delegate must retain its new list item")
        #expect(text.selectedRange == NSRange(location: expected.utf16.count, length: 0))
        #expect(host.element.frame.height > heightBeforeReturn, "The second actual paragraph must resize the element")
        #expect(board.spec.elements.first?.text?.string == expected,
                "Caret-driven viewport synchronization must see the newly published model text")
        text.insertText("Bread")
        content.string = expected + "Bread"
        #expect(text.text == content.string)
        text.resignFirstResponder()
        board.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        #expect(reopened.spec.elements.first?.text?.string == content.string)
        #expect(reopened.spec.elements.first?.text?.listStyle == style)
        reopened.undo()
        #expect(reopened.spec.elements.first?.text?.string == initial)
        reopened.redo()
        #expect(reopened.spec.elements.first?.text?.string == content.string)
    }

    @Test func nativeFontSizeActionPublishesFittedGeometryAndPreservesCaretHistoryAndSavedText() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-font-frame-\(UUID().uuidString).mbnote")
        let previousTextStyle = UserDefaults.standard.object(forKey: "textStyle")
        defer {
            try? FileManager.default.removeItem(at: root)
            if let previousTextStyle { UserDefaults.standard.set(previousTextStyle, forKey: "textStyle") }
            else { UserDefaults.standard.removeObject(forKey: "textStyle") }
        }
        let package = try NotePackage.create(at: root, manifest: NoteManifest(title: "Native fitted font frame",
            kind: .whiteboard, accentColor: "#4C3AD6", defaultPaper: PaperRef(template: .blankPaper)))
        let board = try WhiteboardModel(package: package)
        let content = "First line\nSecond line"
        board.addElement(.text(content, frame: Rect(x: -100, y: 20, width: 280, height: 34)))
        board.mode = .text
        let controller = WhiteboardCanvasController(model: board)
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window: UIWindow
        if let scene = previous?.windowScene { window = UIWindow(windowScene: scene) }
        else { window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667)) }
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.setNeedsLayout(); controller.view.layoutIfNeeded(); controller.apply()
        defer {
            WhiteboardCanvasRepresentable.dismantleUIViewController(controller, coordinator: ())
            board.close(); window.isHidden = true; previous?.makeKey()
        }
        let text = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        let host = try #require(text.delegate as? TextElementView)
        // Establish the original real UIKit fit without adding a format history action.
        controller.elementChanged(host.element, pageID: board.manifest.id, undoable: false)
        let before = try #require(board.spec.elements.first)
        #expect(text.becomeFirstResponder())
        text.selectedRange = NSRange(location: content.utf16.count, length: 0)
        let larger = try #require(descendants(of: controller.view).compactMap { $0 as? UIButton }
            .first { $0.accessibilityIdentifier == "text-format-larger" })
        larger.sendActions(for: .primaryActionTriggered)
        let resized = try #require(board.spec.elements.first)
        #expect(resized.text?.fontSize == 19)
        #expect(resized.frame.height > before.frame.height)
        #expect(resized.frame.height == host.element.frame.height,
                "The format action must publish its fitted native frame, not its pre-format height")
        #expect(text.text == content && resized.text?.string == content)
        #expect(text.selectedRange == NSRange(location: content.utf16.count, length: 0))
        board.undo(); controller.apply()
        #expect(board.spec.elements.first == before)
        #expect(text.text == content)
        board.redo(); controller.apply()
        #expect(board.spec.elements.first == resized)
        #expect(text.text == content)
        board.close()
        let reopened = try WhiteboardModel(package: package)
        defer { reopened.close() }
        #expect(reopened.spec.elements.first == resized)
        #expect(reopened.spec.elements.first?.text?.string == content)
    }

    private func descendants(of view: UIView) -> [UIView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }
}
