import PencilKit
import UIKit

/// Native picker changes and app presets share one owner and one saved configuration.
@MainActor
final class WritingToolCoordinator: NSObject, PKToolPickerObserver {
    let picker: PKToolPicker
    let settings: WritingToolSettings
    private var appliedRevision = -1
    private var isApplying = false
    private var pickerAdoptionSuspended = false

    init(settings: WritingToolSettings) {
        self.settings = settings
        let items: [PKToolPickerItem] = WritingTool.allCases.compactMap { tool in
            guard let type = tool.inkType else { return nil }
            return PKToolPickerInkingItem(type: type, color: tool == .highlighter ? .systemYellow : .black,
                                         width: tool == .highlighter ? 18 : 3, identifier: nil)
        } + [PKToolPickerEraserItem(type: .fixedWidthBitmap), PKToolPickerLassoItem(), PKToolPickerRulerItem()]
        picker = PKToolPicker(toolItems: items)
        super.init()
        // App settings explicitly own persistence, including changes from the native picker.
        picker.stateAutosaveName = nil
        picker.colorUserInterfaceStyle = .light
        isApplying = true
        picker.addObserver(self)
        isApplying = false
    }

    func apply(to canvases: [PKCanvasView], force: Bool = false) {
        guard force || appliedRevision != settings.revision else { return }
        appliedRevision = settings.revision
        let desiredTool = settings.tool
        let desiredRuler = settings.configuration.ruler
        let wasApplying = isApplying
        isApplying = true
        defer { isApplying = wasApplying }
        // Use PencilKit's default item identifiers so its tool setter can find
        // the matching item when updating the saved color, width, or eraser type.
        picker.selectedTool = desiredTool
        // Selecting the existing item by its default identifier also pins the
        // intended ink family when a responder restores the picker's prior item.
        if let item = picker.toolItems.first(where: { item in
            if let desired = desiredTool as? PKInkingTool, let actual = item.tool as? PKInkingTool {
                return desired.inkType == actual.inkType
            }
            if desiredTool is PKEraserTool { return item is PKToolPickerEraserItem }
            return desiredTool is PKLassoTool && item is PKToolPickerLassoItem
        }) { picker.selectedToolItem = item }
        picker.isRulerActive = desiredRuler
        for canvas in canvases { canvas.tool = desiredTool; canvas.isRulerActive = desiredRuler }
    }

    func suspendPickerAdoption() { pickerAdoptionSuspended = true }

    /// App controls own their configuration while a modal changes focus. Restore
    /// that configuration on both sides of UIKit's responder/picker restoration.
    func restoreAfterModal(to canvases: [PKCanvasView], restoringFocus: () -> Void) {
        pickerAdoptionSuspended = true
        apply(to: canvases, force: true)
        restoringFocus()
        apply(to: canvases, force: true)
        pickerAdoptionSuspended = false
    }

    func configure(_ canvas: PKCanvasView) {
        canvas.tool = settings.tool
        canvas.isRulerActive = settings.configuration.ruler
    }

    func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) {
        guard toolPicker === picker, picker.isVisible, !isApplying, !pickerAdoptionSuspended,
              let tool = toolPicker.selectedToolItem.tool else { return }
        settings.adopt(tool)
        appliedRevision = settings.revision
    }

    func toolPickerIsRulerActiveDidChange(_ toolPicker: PKToolPicker) {
        guard toolPicker === picker, picker.isVisible, !isApplying, !pickerAdoptionSuspended else { return }
        settings.configuration.ruler = toolPicker.isRulerActive
    }
}
