import NoteEngine
import NoteIntelligence
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct EditorContent: View {
    @Bindable var model: EditorModel
    var initialPageID: UUID?
    var onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @State private var sheet: EditorSheet?
    @State private var inspectorTab: InspectorTab = .recordings
    @State private var photoItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showDocumentPicker = false
    @State private var showScanner = false
    @State private var title = ""
    @State private var renaming = false
    @State private var didSetup = false
    @State private var softwareKeyboardVisible = false

    private var compact: Bool { sizeClass == .compact }
    private var compactNavigation: Bool { verticalSizeClass == .compact }
    private var compactTyping: Bool { compactNavigation && softwareKeyboardVisible }

    var body: some View {
        NavigationStack {
            NoteCanvasRepresentable(model: model)
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .overlay(alignment: .top) { hud }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        EditorNavigationBar {
                            Button(action: close) {
                                Label("Back", systemImage: "chevron.left")
                                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                                .accessibilityIdentifier("editor-back")
                                .keyboardShortcut("w", modifiers: .command)
                        } title: {
                            titleControl
                        } trailing: {
                            undoRedo
                            moreMenu
                        }
                        EditorToolStrip(mode: $model.mode, identifierPrefix: "editor-mode-", isHidden: compactTyping, onClose: close,
                                        activeToolTitle: model.selectionTools.activeToolTitle,
                                        onFinishTool: { model.canvas?.perform(.finishTool) }) {
                            pagePill
                            Spacer(minLength: 8)
                            Button { sheet = .stickers } label: {
                                Label("Stickers", systemImage: "face.smiling")
                                    .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                            }
                                .accessibilityIdentifier("editor-stickers")
                            insertMenu
                            if model.mode == .pen {
                                Button { model.mode = .view } label: {
                                    Text("Done").frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                                }
                                    .fontWeight(.semibold)
                                    .accessibilityIdentifier("editor-drawing-done")
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if model.recording.state != .idle || model.recording.playingID != nil {
                        RecordingBar(recording: model.recording) {
                            inspectorTab = .recordings
                            sheet = .inspector
                        }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, 12)
                        .padding(.bottom, compact && model.mode != .pen ? 4 : 8)
                    }
                }
                .navigationTitle(model.manifest.title.isEmpty ? "Untitled" : model.manifest.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)

        }
        .modifier(EditorKeyboardVisibility(isVisible: $softwareKeyboardVisible))
        .alert("Rename", isPresented: $renaming) {
            TextField("Title", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { model.rename(title) }
        }
        .onChange(of: renaming) { _, presented in
            if !presented { model.canvas?.restoreFirstResponder() }
        }
        .sheet(item: $sheet, onDismiss: {
            CanvasKeyboardResponderTrace.recordEvent(.editorSheetDismissBeforeRestore)
            model.selectionTools.capturedElement = nil
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            model.canvas?.restoreFirstResponder()
            CanvasKeyboardResponderTrace.recordEvent(.editorSheetDismissAfterRestore)
        }) { sheet in
            EditorSheetContent(model: model, sheet: sheet, inspectorTab: $inspectorTab,
                               dismissSheet: { self.sheet = nil })
        }
        .onChange(of: sheet?.id) { _, presented in
            CanvasKeyboardResponderTrace.recordEvent(presented == nil ? .editorSheetNone : .editorSheetSome)
            if presented != nil { model.canvas?.suspendFirstResponder() }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) {
            guard let item = photoItem else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { model.addImage(data) }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $showDocumentPicker, allowedContentTypes: DocumentImporter.supportedTypes) { result in
            guard case .success(let url) = result else { return }
            Task {
                let scoped = url.startAccessingSecurityScopedResource()
                await model.appendDocument(url)
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            DocumentScannerView(onError: { model.errorMessage = $0.localizedDescription }) { url in Task { await model.appendDocument(url) } }
                .ignoresSafeArea()
        }
        .alert("Something Went Wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: {
            if !$0 {
                WriteErrorOKEventDiagnostics.record("binding-before-clear", errorPresent: model.errorMessage != nil)
                model.errorMessage = nil
                WriteErrorOKEventDiagnostics.record("binding-after-clear", errorPresent: model.errorMessage != nil)
            }
        })) {
            Button("OK") {
                WriteErrorOKEventDiagnostics.record("handler-entry", errorPresent: model.errorMessage != nil)
                model.errorMessage = nil
                WriteErrorOKEventDiagnostics.record("handler-after-clear", errorPresent: model.errorMessage != nil)
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: scenePhase) {
            if scenePhase != .active { model.save() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: model.hud) { _, new in new != nil }
        .onAppear(perform: setUp)
        .focusedSceneValue(\.editorActions, EditorActions(undo: { model.undo() }, redo: { model.redo() },
            canUndo: model.canUndo, canRedo: model.canRedo,
            setMode: { model.mode = $0 }, deleteSelection: { model.canvas?.deleteSelection() }))
        #if DEBUG
        .task {
            // Screenshot hook: `-scrollToLastPage` jumps to the end after opening.
            guard ProcessInfo.processInfo.arguments.contains("-scrollToLastPage") else { return }
            try? await Task.sleep(for: .seconds(1))
            model.canvas?.scroll(toPage: model.pageCount - 1, animated: false)
        }
        #endif
    }

    private func setUp() {
        guard !didSetup else { return }
        didSetup = true
        if let pageID = initialPageID, let index = model.manifest.pages.firstIndex(where: { $0.id == pageID }) {
            model.currentPageIndex = index
            model.pendingScroll = index
        }
    }

    private func close() {
        if Bundle.main.object(forInfoDictionaryKey: "MBNotesUIAutomation") as? String == "YES" {
            print("[Canvas interaction] Back action requested")
        }
        model.close()
        app.refreshLibrary()
        onClose()
    }

    // MARK: Toolbar

    private var titleControl: some View {
        Menu { titleMenu } label: {
            EditorNavigationTitle(title: model.manifest.title,
                                  detail: "Page \(model.currentPageIndex + 1) of \(model.pageCount)", showsMenu: true)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel(model.manifest.title.isEmpty ? "Untitled" : model.manifest.title)
        .accessibilityValue("Page \(model.currentPageIndex + 1) of \(model.pageCount)")
        .accessibilityIdentifier("editor-title-menu")
    }

    /// While on, handwriting turns into text a moment after the pen lifts.
    private var convertToggle: some View {
        Toggle(isOn: $model.convertMode) {
            Label("Convert Handwriting", systemImage: model.convertMode ? "character.cursor.ibeam" : "pencil.and.scribble")
        }
        .toggleStyle(.button)
        .onChange(of: model.convertMode) { _, on in
            if on {
                model.mode = .pen
                model.flash("Write, and it turns into text")
            }
        }
    }

    private var insertMenu: some View {
        Menu {
            Button { showPhotoPicker = true } label: { Label("Photo", systemImage: "photo") }
            if DocumentScannerView.isSupported {
                Button { showScanner = true } label: { Label("Scan Document", systemImage: "doc.viewfinder") }
            }
            Button { sheet = .stickers } label: { Label("Sticker or Emoji", systemImage: "face.smiling") }
            Button { model.mode = .text; model.flash("Tap the page to type") } label: { Label("Text Box", systemImage: "textbox") }
            Button { sheet = .shapes } label: { Label("Shape", systemImage: "square.on.circle") }
                .accessibilityIdentifier("editor-insert-shape")
            Button { sheet = .tape } label: { Label("Study Tape", systemImage: "rectangle.fill") }
                .accessibilityIdentifier("editor-insert-tape")
            Button { sheet = .savedElements } label: { Label("Saved Elements", systemImage: "square.on.square") }
                .accessibilityIdentifier("editor-saved-elements")
            Button { showDocumentPicker = true } label: { Label("PDF or Slides", systemImage: "doc.badge.plus") }
            Divider()
            Button { model.addPage() } label: { Label("Page After This One", systemImage: "plus.rectangle.portrait") }
            Button { model.addPage(after: model.currentPageIndex - 1) } label: { Label("Page Before This One", systemImage: "plus.rectangle.portrait.fill") }
        } label: {
            Label("Insert", systemImage: "plus")
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("editor-insert")
    }

    private var undoRedo: some View {
        EditorHistoryControls(canUndo: model.canUndo, canRedo: model.canRedo,
            undoLabel: model.undoTitle.isEmpty ? "Undo" : "Undo \(model.undoTitle)",
            redoLabel: model.redoTitle.isEmpty ? "Redo" : "Redo \(model.redoTitle)",
            identifierPrefix: "editor-", onUndo: { model.undo() }, onRedo: { model.redo() })
            .frame(width: 88, height: 44)
    }

    private var pagePill: some View {
        Button { sheet = .pages } label: {
            Label("\(model.currentPageIndex + 1)/\(model.pageCount)", systemImage: "square.stack")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel("Page \(model.currentPageIndex + 1) of \(model.pageCount)")
        .accessibilityIdentifier("editor-pages")
    }

    private var recordButton: some View {
        Button {
            Task {
                if model.recording.state.isCapturing { await model.recording.stop() } else { await model.recording.start() }
            }
        } label: {
            Label(model.recording.state.isCapturing ? "Stop Recording" : "Record", systemImage: model.recording.state.isCapturing ? "stop.circle.fill" : "record.circle")
        }
        .tint(.red)
        .disabled(!(model.recording.state == .idle || model.recording.state.isCapturing))
    }

    private var moreMenu: some View {
        Menu {
            Menu {
                Button { model.canvas?.flushInk(); sheet = .writing } label: { Label("Drawing Tools", systemImage: "pencil.tip.crop.circle") }
                    .accessibilityIdentifier("editor-writing-tools")
                CanvasSelectionMenu(tools: model.selectionTools, prefix: "editor-", perform: { model.canvas?.perform($0) },
                                    options: { sheet = .selectionOptions }, saveElement: { sheet = .saveElement })
                Toggle("Eyedropper", isOn: Binding(get: { model.selectionTools.eyedropperEnabled }, set: { model.canvas?.perform(.eyedropper($0)) }))
                    .accessibilityIdentifier("editor-eyedropper")
                Toggle("Laser Pointer", isOn: Binding(get: { model.selectionTools.laserEnabled }, set: { model.canvas?.perform(.laser($0)) }))
                    .accessibilityIdentifier("editor-laser")
                Toggle("Zoom Writing", isOn: Binding(get: { model.selectionTools.zoomWritingEnabled }, set: { model.canvas?.perform(.zoomWriting($0)) }))
                    .accessibilityIdentifier("editor-zoom-writing")
            } label: { Label("Writing", systemImage: "pencil.and.outline") }
            .accessibilityIdentifier("editor-writing")
            Button { sheet = .find } label: { Label("Find in Note", systemImage: "magnifyingglass") }
                .accessibilityIdentifier("editor-find")
            Section {
                Button { model.canvas?.zoomToFit(animated: true) } label: { Label("Fit Page", systemImage: "arrow.down.right.and.arrow.up.left") }
                    .keyboardShortcut("0", modifiers: .command)
                Button { sheet = .paper } label: { Label("Paper…", systemImage: "doc.richtext") }
                pageDirectionPicker
                shareMenu
            }
            Section {
                Button(action: beginRename) { Label("Rename…", systemImage: "pencil") }
                Menu {
                    Button { sheet = .convert } label: { Label("Convert Page to Text…", systemImage: "character.textbox") }
                    convertToggle
                    Toggle(isOn: $model.shapeSnapping) { Label("Snap Shapes", systemImage: "square.on.circle") }
                    Toggle(isOn: $model.fingerDrawing) { Label("Draw with Finger", systemImage: "hand.draw") }
                } label: { Label("Handwriting", systemImage: "pencil.and.scribble") }
                .accessibilityIdentifier("editor-handwriting")
                recordButton
                Button { sheet = .inspector } label: { Label("Transcripts and AI", systemImage: "sparkles") }
                    .accessibilityIdentifier("editor-inspector")
            }
            if let selection = model.selection,
               let page = model.manifest.pages.first(where: { $0.id == selection.pageID }),
               let element = page.elements.first(where: { $0.id == selection.elementID }) {
                Menu {
                    if element.shape != nil {
                        Button { sheet = .shapeStyle } label: { Label("Shape Style", systemImage: "paintbrush") }
                            .accessibilityIdentifier("editor-shape-style")
                            .disabled(element.editingLocked)
                        if element.shape?.type == .line || element.shape?.type == .arrow {
                            Button("Connect Shapes") { sheet = .connections }.accessibilityIdentifier("editor-shape-connections")
                                .disabled(element.editingLocked)
                        }
                    }
                    if element.image != nil {
                        Button("Crop Image") { sheet = .imageCrop }.accessibilityIdentifier("editor-image-crop")
                            .disabled(element.editingLocked)
                    }
                    Button(element.editingLocked ? "Unlock" : "Lock") {
                        var changed = element
                        changed.isLocked = !element.editingLocked
                        if changed.shape != nil { changed.shape?.isLocked = changed.isLocked }
                        model.updateElement(changed, onPage: page.id)
                    }.accessibilityIdentifier(element.editingLocked ? "editor-selection-unlock" : "editor-selection-lock")
                    Button { model.canvas?.elementDuplicated(element, pageID: page.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                        .accessibilityIdentifier("editor-selection-duplicate")
                    Menu {
                        Button("Bring to Front") { model.bringToFront(element.id, onPage: page.id) }
                        Button("Send to Back") { model.sendToBack(element.id, onPage: page.id) }
                    } label: { Label("Arrange", systemImage: "square.3.layers.3d") }
                    .accessibilityIdentifier("editor-selection-arrange")
                    Button(role: .destructive) { model.removeElement(element.id, onPage: page.id) } label: { Label("Delete Object", systemImage: "trash") }
                        .accessibilityIdentifier("editor-selection-delete")
                        .disabled(element.editingLocked)
                } label: { Label("Selected Object", systemImage: "square.dashed") }
                .accessibilityIdentifier("editor-selected-object")
            }
        } label: {
            Label("More", systemImage: "ellipsis")
                .frame(minWidth: 44, minHeight: 44).contentShape(.rect)
        }
        .accessibilityIdentifier("editor-more")
    }

    @ViewBuilder private var titleMenu: some View {
        Button(action: beginRename) { Label("Rename…", systemImage: "pencil") }
        Button { sheet = .pages } label: { Label("All Pages", systemImage: "square.grid.2x2") }
        pageDirectionPicker
        Button { sheet = .paper } label: { Label("Paper…", systemImage: "doc.richtext") }
        shareMenu
    }

    private var pageDirectionPicker: some View {
        Menu {
            Button { sheet = .pages } label: { Label("All Pages", systemImage: "square.grid.2x2") }
            Picker("Direction", selection: $model.pageAxis) {
                Label("Side by Side", systemImage: "rectangle.split.2x1").tag(PageLayout.Axis.horizontal)
                Label("Continuous", systemImage: "rectangle.split.1x2").tag(PageLayout.Axis.vertical)
            }
            .pickerStyle(.inline)
        } label: { Label("Pages", systemImage: "square.stack") }
        .accessibilityIdentifier("editor-page-direction")
    }

    private func beginRename() {
        model.canvas?.suspendFirstResponder()
        title = model.manifest.title
        renaming = true
    }

    private var shareMenu: some View {
        Menu {
            ShareLink(item: NotePDFExport(package: model.package, catalog: app.catalog, prepare: { [model] in try await EditorSharePreparation.note(model, recognizeHandwriting: true) }), preview: SharePreview(model.manifest.title)) {
                Label("PDF", systemImage: "doc.richtext")
            }
            ShareLink(item: NotePDFExport(package: model.package, catalog: app.catalog, includeTranscripts: true, prepare: { [model] in try await EditorSharePreparation.note(model, recognizeHandwriting: true) }), preview: SharePreview(model.manifest.title)) {
                Label("PDF with Transcripts", systemImage: "text.document")
            }
            ShareLink(item: NoteArchiveExport(package: model.package, prepare: { [model] in try await EditorSharePreparation.note(model) }), preview: SharePreview(model.manifest.title)) {
                Label("MB Notes File", systemImage: "doc.zipper")
            }
            if !model.manifest.recordings.isEmpty {
                ShareLink(item: NoteArchiveExport(package: model.package, includeRecordings: false, prepare: { [model] in try await EditorSharePreparation.note(model) }), preview: SharePreview(model.manifest.title)) {
                    Label("MB Notes File Without Recordings", systemImage: "doc.zipper")
                }
            }
        } label: {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("editor-share")
    }

    private var hud: some View {
        Group {
            if let message = model.hud {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, 8)
        .animation(.snappy, value: model.hud)
        .allowsHitTesting(false)
    }
}

enum EditorSheet: String, Identifiable {
    case pages, paper, stickers, convert, inspector, writing, shapes, tape, shapeStyle
    case find, selectionOptions, saveElement, savedElements, connections, imageCrop
    var id: String { rawValue }
}
