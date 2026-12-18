import NoteEngine
import SwiftUI

/// Modal editing tasks keep their state out of the canvas and navigation controls.
struct EditorSheetContent: View {
    @Bindable var model: EditorModel
    let sheet: EditorSheet
    @Binding var inspectorTab: InspectorTab
    let dismissSheet: () -> Void

    var body: some View {
            switch sheet {
            case .pages: PageNavigator(model: model)
            case .paper: PaperSheet(model: model)
            case .stickers: StickerPicker { model.addSticker($0) } onEmoji: { model.addEmoji($0) }
            case .convert: ConvertPageSheet(model: model)
            case .writing: WritingToolsSheet(settings: model.writingTools, clearPage: model.clearCurrentPage, onFinish: { model.mode = .pen })
            case .shapes: ShapePickerSheet(onInsert: model.insertShape)
            case .tape: TapePickerSheet(onInsert: model.insertTape)
            case .shapeStyle:
                if let selection = model.selection,
                   let page = model.manifest.pages.first(where: { $0.id == selection.pageID }),
                   let element = page.elements.first(where: { $0.id == selection.elementID }), let content = element.shape {
                    ShapeStyleSheet(content: content) { shape in
                        var changed = element; changed.shape = shape
                        model.updateElement(changed, onPage: page.id)
                    }
                }
            case .find: NoteFindSheet(model: model)
            case .selectionOptions:
                CanvasSelectionOptionsSheet(tools: model.selectionTools, perform: { model.canvas?.perform($0) })
            case .saveElement:
                if let clipboard = model.selectionTools.capturedElement { SaveElementSheet(clipboard: clipboard) }
                else { SaveElementUnavailableSheet() }
            case .savedElements:
                SavedElementsSheet { clipboard in
                    do { try clipboard.write(); model.canvas?.perform(.paste) }
                    catch { model.errorMessage = error.localizedDescription }
                }
            case .connections:
                if let selection = model.selection,
                   let page = model.manifest.pages.first(where: { $0.id == selection.pageID }),
                   let element = page.elements.first(where: { $0.id == selection.elementID }) {
                    ShapeConnectionsSheet(element: element, elements: page.elements) { shape in
                        var changed = element; changed.shape = shape
                        model.updateElement(changed, onPage: page.id)
                    }
                }
            case .imageCrop:
                if let selection = model.selection,
                   let page = model.manifest.pages.first(where: { $0.id == selection.pageID }),
                   let element = page.elements.first(where: { $0.id == selection.elementID }),
                   let file = element.image, let url = model.package.fileURL(file), let image = UIImage(contentsOfFile: url.path) {
                    ImageCropSheet(image: image, crop: element.imageCrop) { crop in
                        var changed = element; changed.imageCrop = crop
                        model.updateElement(changed, onPage: page.id)
                    }
                }
            case .inspector:
                NavigationStack {
                    NoteInspector(model: model, tab: $inspectorTab) { dismissSheet() }
                        .navigationTitle("Transcripts and AI")
                        .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
    }
}
