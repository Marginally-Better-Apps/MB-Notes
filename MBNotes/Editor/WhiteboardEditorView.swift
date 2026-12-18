import NoteEngine
import SwiftUI

struct WhiteboardEditorView: View {
    @Bindable var model: WhiteboardModel
    var onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var softwareKeyboardVisible = false
    @State private var renaming = false
    @State private var title = ""
    @State private var sheet: WhiteboardSheet?

    private var compactNavigation: Bool { verticalSizeClass == .compact }
    private var compactTyping: Bool { compactNavigation && softwareKeyboardVisible }

    var body: some View {
        NavigationStack {
            WhiteboardCanvasRepresentable(model: model)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        EditorNavigationBar {
                            closeButton
                        } title: {
                            EditorNavigationTitle(title: model.manifest.title, detail: "Infinite canvas")
                        } trailing: {
                            HStack(spacing: 0) { historyControls; moreMenu }
                        }
                        EditorToolStrip(mode: $model.mode, identifierPrefix: "whiteboard-mode-", isHidden: compactTyping, onClose: close,
                                        activeToolTitle: model.selectionTools.activeToolTitle,
                                        onFinishTool: { model.controller?.perform(.finishTool) }) {
                            Button { sheet = .stickers } label: {
                                Label("Stickers", systemImage: "face.smiling")
                                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                                .accessibilityIdentifier("whiteboard-stickers")
                            insertMenu
                            Spacer(minLength: 8)
                            Button { model.controller?.move(to: .zero) } label: {
                                Label("Origin", systemImage: "scope")
                                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                                .accessibilityLabel("Return to Origin")
                                .accessibilityIdentifier("whiteboard-origin")
                            if model.isDrawing {
                                Button { model.isDrawing = false } label: {
                                    Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                                }
                                    .fontWeight(.semibold)
                                    .accessibilityIdentifier("whiteboard-drawing-done")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .navigationTitle(model.manifest.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
        }
        .modifier(EditorKeyboardVisibility(isVisible: $softwareKeyboardVisible))
        .sheet(item: $sheet, onDismiss: {
            model.selectionTools.capturedElement = nil
            model.controller?.restoreFirstResponder()
        }) {
            WhiteboardEditingSheet(model: model, sheet: $0)
        }
        .onChange(of: sheet?.id) { _, presented in
            if presented != nil { model.controller?.suspendFirstResponder() }
        }
        .alert("Rename Whiteboard", isPresented: $renaming) {
            TextField("Title", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(title) }
        }
        .alert("Couldn't Save Whiteboard", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: { Text(model.errorMessage ?? "") }
        .onChange(of: renaming) { _, presented in
            if presented { model.controller?.suspendFirstResponder() }
            else { model.controller?.restoreFirstResponder() }
        }
        .onChange(of: phase) {
            if phase != .active { model.controller?.flush(); model.controller?.rememberViewport(); model.save() }
        }
    }

    private func close() {
        model.close()
        app.refreshLibrary()
        onClose()
    }

    private var closeButton: some View {
        Button(action: close) {
            Label("Back", systemImage: "chevron.left")
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
            .accessibilityIdentifier("whiteboard-back")
    }

    private var historyControls: some View {
        EditorHistoryControls(canUndo: model.canUndo, canRedo: model.canRedo,
            identifierPrefix: "whiteboard-", onUndo: { model.undo() }, onRedo: { model.redo() })
            .frame(width: 88, height: 44)
    }

    private var insertMenu: some View {
        Menu {
            Button("Shape") { sheet = .shapes }.accessibilityIdentifier("whiteboard-insert-shape")
            Button("Study Tape") { sheet = .tape }.accessibilityIdentifier("whiteboard-insert-tape")
            Button("Saved Elements") { sheet = .savedElements }.accessibilityIdentifier("whiteboard-saved-elements")
        } label: {
            Label("Insert", systemImage: "plus").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }.accessibilityIdentifier("whiteboard-insert")
    }

    private var moreMenu: some View {
        Menu {
            Menu {
                Button { model.controller?.flush(); sheet = .writing } label: { Label("Drawing Tools", systemImage: "pencil.tip.crop.circle") }
                    .accessibilityIdentifier("whiteboard-writing-tools")
                CanvasSelectionMenu(tools: model.selectionTools, prefix: "whiteboard-", perform: { model.controller?.perform($0) },
                                    options: { sheet = .selectionOptions }, saveElement: { sheet = .saveElement })
                Toggle("Eyedropper", isOn: Binding(get: { model.selectionTools.eyedropperEnabled }, set: { model.controller?.perform(.eyedropper($0)) }))
                    .accessibilityIdentifier("whiteboard-eyedropper")
                Toggle("Laser Pointer", isOn: Binding(get: { model.selectionTools.laserEnabled }, set: { model.controller?.perform(.laser($0)) }))
                    .accessibilityIdentifier("whiteboard-laser")
                Toggle("Zoom Writing", isOn: Binding(get: { model.selectionTools.zoomWritingEnabled }, set: { model.controller?.perform(.zoomWriting($0)) }))
                    .accessibilityIdentifier("whiteboard-zoom-writing")
            } label: { Label("Writing", systemImage: "pencil.and.scribble") }
            .accessibilityIdentifier("whiteboard-writing")
            if let element = model.spec.elements.first(where: { $0.id == model.selection }) {
                Section("Selected Object") {
                    if element.shape != nil {
                        Button("Shape Style") { sheet = .shapeStyle }.accessibilityIdentifier("whiteboard-shape-style")
                            .disabled(element.editingLocked)
                        if element.shape?.type == .line || element.shape?.type == .arrow {
                            Button("Connect Shapes") { sheet = .connections }.accessibilityIdentifier("whiteboard-shape-connections")
                                .disabled(element.editingLocked)
                        }
                    }
                    if element.kind == .image {
                        Button("Crop Image") { sheet = .imageCrop }.accessibilityIdentifier("whiteboard-image-crop")
                            .disabled(element.editingLocked)
                    }
                    Button(element.editingLocked ? "Unlock Object" : "Lock Object") {
                        var changed = element
                        changed.isLocked = !element.editingLocked
                        changed.shape?.isLocked = changed.isLocked
                        model.updateElement(changed)
                    }.accessibilityIdentifier(element.editingLocked ? "whiteboard-selection-unlock" : "whiteboard-selection-lock")
                    Button {
                        var copy = element
                        copy.id = UUID()
                        copy.frame.x += 20
                        copy.frame.y += 20
                        copy.isLocked = false
                        copy.shape?.isLocked = false
                        copy.shape?.startAttachment = nil
                        copy.shape?.endAttachment = nil
                        model.addElement(copy)
                    } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    .accessibilityIdentifier("whiteboard-selection-duplicate")
                    Menu {
                        Button("Bring to Front") { model.arrangeElement(element.id, front: true) }
                        Button("Send to Back") { model.arrangeElement(element.id, front: false) }
                    } label: { Label("Arrange", systemImage: "square.3.layers.3d") }
                    .accessibilityIdentifier("whiteboard-selection-arrange")
                    Button(role: .destructive) { model.removeElement(element.id) } label: { Label("Delete Object", systemImage: "trash") }
                        .disabled(element.editingLocked).accessibilityIdentifier("whiteboard-selection-delete")
                }
            }
            Button { title = model.manifest.title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
            Toggle(isOn: $model.fingerDrawing) { Label("Draw with Finger", systemImage: "hand.draw") }
            ShareLink(item: NoteArchiveExport(package: model.package, prepare: { [model] in try EditorSharePreparation.whiteboard(model) }), preview: SharePreview(model.manifest.title)) { Label("Share Whiteboard", systemImage: "square.and.arrow.up") }
        } label: {
            Label("More", systemImage: "ellipsis")
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("whiteboard-more")
    }
}
