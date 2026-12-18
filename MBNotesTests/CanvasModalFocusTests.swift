import NoteEngine
import PencilKit
import Testing
import UIKit
@testable import MBNotes

@MainActor
@Suite struct CanvasModalFocusTests {
    @Test func noteControllerInputFocusEndsWithoutBreakingPenSelectionModalAndPaste() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("note-controller-input-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = NoteFactory.note(title: "Controller input focus", accentColor: "#4C3AD6",
            paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty)
        let package = try LibraryStore(root: root).createNote(manifest, in: root)
        let model = try EditorModel(package: package, catalog: .empty)
        model.addElement(.text("Typed content", frame: Rect(x: 80, y: 80, width: 240, height: 60)), toPage: 0)
        model.mode = .text
        let controller = NoteCanvasController(model: model)
        model.canvas = controller
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: try #require(previous?.windowScene))
        window.rootViewController = controller
        window.makeKeyAndVisible(); controller.view.layoutIfNeeded(); controller.apply()
        let clipboard = UIPasteboard.general.items
        defer {
            UIPasteboard.general.items = clipboard
            model.close(); window.isHidden = true; previous?.makeKey()
        }
        let canvas = try #require(controller.inkCanvas(onPage: model.manifest.pages[0].id))
        func descendants(of view: UIView) -> [UIView] {
            view.subviews.flatMap { [$0] + descendants(of: $0) }
        }
        let text = try #require(descendants(of: controller.view).compactMap { $0 as? UITextView }
            .first { $0.accessibilityIdentifier == "note-text-editor" })
        #expect(text.inputView == nil, "The real text editor must retain the system text keyboard")
        #expect(text.becomeFirstResponder())
        // A native menu must not promote the controller above the real text
        // responder and retain that responder's software input session.
        #expect(!controller.canBecomeFirstResponder)
        #expect(!controller.becomeFirstResponder())
        #expect(!controller.isFirstResponder && text.isFirstResponder)
        controller.finishTextEditing(); controller.apply()
        #expect(model.mode == .view)
        #expect(!controller.isFirstResponder && !text.isFirstResponder && !canvas.isFirstResponder)

        model.mode = .pen; controller.apply()
        #expect(canvas.isFirstResponder, "Pen mode must still focus the actual native drawing canvas")
        let inkInput = try #require(canvas.inputView)
        #expect(inkInput.frame.height == 0, "Drawing focus must not request a software text keyboard")
        controller.perform(.activateLasso(rectangle: true))
        #expect(model.mode == .view && model.selectionTools.isActive)
        #expect(!controller.isFirstResponder && !canvas.isFirstResponder)
        #expect(!controller.becomeFirstResponder())
        model.mode = .select; controller.apply()
        #expect(!controller.isFirstResponder, "A non-drawing mode must release controller-owned input too")

        model.mode = .pen; controller.apply()
        #expect(!controller.becomeFirstResponder())
        #expect(canvas.isFirstResponder)
        controller.suspendFirstResponder()
        #expect(!controller.isFirstResponder && !canvas.isFirstResponder)
        let field = UITextField(frame: CGRect(x: 24, y: 24, width: 260, height: 44))
        controller.view.addSubview(field)
        #expect(field.inputView == nil, "Modal text fields must retain their system text keyboard")
        #expect(field.becomeFirstResponder())
        controller.apply()
        #expect(field.isFirstResponder, "Modal text owns its actual native input session")
        controller.restoreFirstResponder()
        #expect(!field.isFirstResponder && !controller.isFirstResponder && canvas.isFirstResponder)
        #expect(canvas.inputView === inkInput && inkInput.frame.height == 0,
                "Returning from a modal must retain the same non-text input contract")

        // Exercise actual nil-target action routing from the native drawing
        // responder. The controller handles paste without owning keyboard input.
        UIPasteboard.general.string = "Pasted after controller focus release"
        #expect(!controller.canBecomeFirstResponder && canvas.isFirstResponder)
        #expect(controller.canPerformAction(#selector(UIResponderStandardEditActions.paste(_:)), withSender: nil))
        let action = #selector(UIResponderStandardEditActions.paste(_:))
        #expect(canvas.target(forAction: action, withSender: nil) as? NoteCanvasController === controller)
        #expect(UIApplication.shared.sendAction(action, to: nil, from: nil, for: nil))
        #expect(model.manifest.pages[0].elements.contains {
            $0.text?.string == "Pasted after controller focus release"
        })
    }

    @Test(arguments: [WritingTool.fountain, .ballpoint])
    func modalToolSurvivesDelayedNativePickerChangesAndResumesUserAdoption(tool: WritingTool) async throws {
        let name = "modal-picker-authority-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = WritingToolSettings(defaults: defaults)
        let coordinator = WritingToolCoordinator(settings: settings)
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: try #require(previous?.windowScene))
        let host = UIViewController()
        window.rootViewController = host
        window.makeKeyAndVisible()
        let canvas = PKCanvasView(frame: CGRect(x: 0, y: 100, width: 360, height: 400))
        host.view.addSubview(canvas)
        coordinator.picker.addObserver(canvas)
        #expect(canvas.becomeFirstResponder())
        coordinator.apply(to: [canvas], force: true)
        coordinator.picker.setVisible(true, forFirstResponder: canvas)
        defer {
            coordinator.picker.setVisible(false, forFirstResponder: canvas)
            coordinator.picker.removeObserver(canvas)
            window.isHidden = true
            previous?.makeKey()
        }
        let oldBrush = try #require(coordinator.picker.toolItems.first {
            ($0.tool as? PKInkingTool)?.inkType == .pen
        })
        let pencil = try #require(coordinator.picker.toolItems.first {
            ($0.tool as? PKInkingTool)?.inkType == .pencil
        })
        coordinator.suspendPickerAdoption()
        coordinator.picker.setVisible(false, forFirstResponder: canvas)
        let field = UITextField(frame: CGRect(x: 24, y: 24, width: 260, height: 44))
        host.view.addSubview(field)
        #expect(field.becomeFirstResponder())
        settings.select(tool)
        settings.selectedColor = "#F76CA0"
        settings.selectedWidth = 4.5
        settings.configuration.ruler = true
        coordinator.apply(to: [canvas])
        let chosen = settings.configuration
        // Use the real picker and its observer delivery on a later main-loop turn,
        // as UIKit can do when restoring an old responder's selected item.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                coordinator.picker.selectedToolItem = oldBrush
                coordinator.picker.isRulerActive = false
                continuation.resume()
            }
        }
        #expect(settings.configuration == chosen)
        #expect(field.isFirstResponder)
        coordinator.restoreAfterModal(to: [canvas]) {
            field.resignFirstResponder()
            #expect(canvas.becomeFirstResponder())
            coordinator.picker.setVisible(true, forFirstResponder: canvas)
            coordinator.picker.selectedToolItem = oldBrush
        }
        try await Task.sleep(for: .milliseconds(350))
        #expect(settings.configuration == chosen)
        #expect(canvas.isFirstResponder)
        let applied = try #require(canvas.tool as? PKInkingTool)
        let selected = try #require(coordinator.picker.selectedToolItem.tool as? PKInkingTool)
        #expect(applied.inkType == tool.inkType)
        #expect(selected.inkType == tool.inkType)
        #expect(abs(applied.width - 4.5) < 0.001)
        #expect(abs(selected.width - 4.5) < 0.001)
        #expect(canvas.isRulerActive && coordinator.picker.isRulerActive)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        applied.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #expect(ColorSpec.hexString(r: red, g: green, b: blue) == "#F76CA0")
        selected.color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #expect(ColorSpec.hexString(r: red, g: green, b: blue) == "#F76CA0")
        #expect(WritingToolSettings(defaults: defaults).configuration == chosen)
        coordinator.picker.selectedToolItem = pencil
        try await Task.sleep(for: .milliseconds(350))
        #expect(settings.configuration.tool == .pencil,
                "Modal suspension must end so real subsequent picker selections update app settings")
        #expect((canvas.tool as? PKInkingTool)?.inkType == .pencil)
    }

    @Test func whiteboardModalFieldKeepsFocusThroughWritingUpdates() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("board-modal-focus-\(UUID().uuidString).mbnote")
        defer { try? FileManager.default.removeItem(at: root) }
        let package = try NotePackage.create(at: root,
            manifest: NoteFactory.whiteboard(title: "Modal focus", accentColor: "#8056F6"))
        let model = try WhiteboardModel(package: package)
        let controller = WhiteboardCanvasController(model: model)
        model.controller = controller
        model.mode = .pen
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let window = UIWindow(windowScene: try #require(previous?.windowScene))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        defer { model.close(); window.isHidden = true; previous?.makeKey() }
        #expect(controller.canvas.becomeFirstResponder())
        controller.suspendFirstResponder()
        let field = UITextField(frame: CGRect(x: 24, y: 24, width: 260, height: 44))
        controller.view.addSubview(field)
        #expect(field.becomeFirstResponder())
        model.writingTools.select(.fountain)
        controller.apply()
        #expect(field.isFirstResponder)
        #expect(!controller.canvas.isFirstResponder)
        model.mode = .view
        controller.apply()
        model.mode = .pen
        controller.apply()
        #expect(field.isFirstResponder)
        controller.restoreFirstResponder()
        #expect(controller.canvas.isFirstResponder)
        #expect(model.writingTools.configuration.tool == .fountain)
        #expect((controller.canvas.tool as? PKInkingTool)?.inkType == .fountainPen)
    }

    @Test func modalFieldKeepsFocusThroughPickerGeometryAndPageNavigation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("modal-focus-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let manifest = NoteFactory.note(title: "Modal focus", accentColor: "#4C3AD6", paper: PaperRef(template: .blankPaper), size: .letter, catalog: .empty)
        let package = try LibraryStore(root: root).createNote(manifest, in: root)
        let model = try EditorModel(package: package, catalog: .empty)
        let controller = NoteCanvasController(model: model)
        model.canvas = controller
        model.mode = .pen
        let previous = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)
        let scene = try #require(previous?.windowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.layoutIfNeeded()
        defer { model.close(); window.isHidden = true; previous?.makeKey() }
        let canvas = try #require(controller.inkCanvas(onPage: model.manifest.pages[0].id))
        #expect(canvas.becomeFirstResponder())
        controller.suspendFirstResponder()
        let field = UITextField(frame: CGRect(x: 24, y: 24, width: 260, height: 44))
        controller.view.addSubview(field)
        #expect(field.becomeFirstResponder())
        controller.updatePickerLayout(isVisible: false, obscuredFrame: .zero)
        controller.scroll(toPage: 0, animated: false)
        controller.focusCurrentPage()
        controller.apply()
        #expect(field.isFirstResponder)
        #expect(!canvas.isFirstResponder)
        #expect(model.mode == .pen)
        field.resignFirstResponder()
        controller.restoreFirstResponder()
        #expect(canvas.isFirstResponder)
    }
}
