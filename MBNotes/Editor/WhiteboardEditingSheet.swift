import NoteEngine
import SwiftUI

enum WhiteboardSheet: String, Identifiable {
    case stickers, writing, shapes, tape, shapeStyle, selectionOptions, saveElement, savedElements, connections, imageCrop
    var id: String { rawValue }
}

struct WhiteboardEditingSheet: View {
    @Bindable var model: WhiteboardModel
    let sheet: WhiteboardSheet
    private var selectedElement: PageElement? { model.spec.elements.first { $0.id == model.selection } }

    var body: some View {
        switch sheet {
        case .stickers: StickerPicker(onPick: model.addSticker, onEmoji: model.addEmoji)
        case .writing:
            WritingToolsSheet(settings: model.writingTools, clearPage: { model.controller?.clearVisibleArea() },
                clearTitle: "Clear Visible Area", clearMessage: "Remove ink and objects in the visible area. You can undo this change.",
                onFinish: { model.mode = .pen })
        case .shapes: ShapePickerSheet(onInsert: model.insertShape)
        case .tape: TapePickerSheet(onInsert: model.insertTape)
        case .shapeStyle:
            if let element = selectedElement, let content = element.shape {
                ShapeStyleSheet(content: content) { shape in
                    var changed = element; changed.shape = shape; model.updateElement(changed)
                }
            }
        case .selectionOptions:
            CanvasSelectionOptionsSheet(tools: model.selectionTools, perform: { model.controller?.perform($0) })
        case .saveElement:
            if let clipboard = model.selectionTools.capturedElement { SaveElementSheet(clipboard: clipboard) }
            else { SaveElementUnavailableSheet() }
        case .savedElements:
            SavedElementsSheet { clipboard in
                do { try clipboard.write(); model.controller?.perform(.paste) }
                catch { model.errorMessage = error.localizedDescription }
            }
        case .connections:
            if let element = selectedElement {
                ShapeConnectionsSheet(element: element, elements: model.spec.elements) { shape in
                    var changed = element; changed.shape = shape; model.updateElement(changed)
                }
            }
        case .imageCrop:
            if let element = selectedElement, let file = element.image,
               let url = model.package.fileURL(file), let image = UIImage(contentsOfFile: url.path) {
                ImageCropSheet(image: image, crop: element.imageCrop) { crop in
                    var changed = element; changed.imageCrop = crop; model.updateElement(changed)
                }
            }
        }
    }
}
