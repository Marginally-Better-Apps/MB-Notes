import NoteEngine
import PencilKit
import SwiftUI

/// Change the paper for this page or the whole note, and tune template parameters.
struct PaperSheet: View {
    let model: EditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selection = ContentRef.blankPaper
    @State private var parameters: [String: Double] = [:]
    @State private var scope = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Apply To", selection: $scope) {
                        Text("This Page").tag(0)
                        Text("All Pages").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                let template = model.catalog.resolvePaper(selection, embedded: model.manifest.embedded)
                if !template.parameters.isEmpty {
                    Section(template.name) {
                        ForEach(template.parameters.keys.sorted(), id: \.self) { key in
                            let parameter = template.parameters[key]!
                            VStack(alignment: .leading) {
                                Text("\(parameter.label): \(Int(parameters[key] ?? parameter.defaultValue))").font(.subheadline)
                                Slider(value: Binding(get: { parameters[key] ?? parameter.defaultValue }, set: { parameters[key] = $0 }),
                                       in: (parameter.minimum ?? 0)...(parameter.maximum ?? 100), step: parameter.step ?? 1)
                            }
                        }
                    }
                }
                Section("Paper") {
                    PaperGrid(selection: $selection, accent: model.manifest.accentColor, parameters: parameters)
                        .padding(.vertical, 4)
                }
            }
            .navigationTitle("Paper")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", role: .confirm) {
                        let paper = PaperRef(template: selection, parameters: parameters)
                        model.setPaper(paper, allPages: scope == 1)
                        app.preferredPaper = paper
                        dismiss()
                    }
                }
            }
            .onAppear {
                let page = model.manifest.pages[safe: model.currentPageIndex]
                selection = page?.paper.template ?? model.manifest.defaultPaper.template
                parameters = page?.paper.parameters ?? [:]
            }
            .onChange(of: selection) { parameters = [:] }
        }
    }
}

/// Recognizes the whole page's handwriting and offers to replace it with typed text.
struct ConvertPageSheet: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isWorking = true

    var body: some View {
        NavigationStack {
            Group {
                if isWorking {
                    ProgressView("Reading your handwriting…")
                } else if text.isEmpty {
                    ContentUnavailableView("No Handwriting Found", systemImage: "scribble", description: Text("Write on this page, then try again."))
                } else {
                    TextEditor(text: $text)
                        .padding()
                }
            }
            .navigationTitle("Convert Page to Text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Use") {
                        Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
                        Button {
                            let index = model.currentPageIndex
                            if let page = model.manifest.pages[safe: index] {
                                model.addElement(.text(text, frame: Rect(x: 60, y: 60, width: page.size.width - 120, height: 200), style: model.textStyle), toPage: index)
                            }
                            dismiss()
                        } label: { Label("Add as Text Box", systemImage: "textbox") }
                        Button {
                            if let page = model.manifest.pages[safe: model.currentPageIndex] {
                                model.replaceInkWithText(text, onPage: page.id)
                            }
                            dismiss()
                        } label: { Label("Replace Handwriting with Text", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    .disabled(text.isEmpty)
                }
            }
            .task {
                model.canvas?.flushInk()
                guard let page = model.manifest.pages[safe: model.currentPageIndex] else { return }
                await model.recognize(page.id)
                text = model.recognitionByPage[page.id]?.text ?? ""
                isWorking = false
            }
        }
    }
}

/// Browse every sticker from every installed pack, or type any emoji.
struct StickerPicker: View {
    var onPick: (ContentRef) -> Void
    var onEmoji: (String) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @AppStorage("recentStickers") private var recentRaw = ""
    @State private var query = ""
    @State private var showingKeyboard = false

    private var recent: [ContentRef] {
        recentRaw.split(separator: "\n").compactMap { ContentRef(rawValue: String($0)) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                let stickers = app.catalog.allStickers.filter { entry in
                    query.isEmpty || entry.sticker.name.localizedCaseInsensitiveContains(query) || entry.sticker.tags.contains { $0.localizedCaseInsensitiveContains(query) }
                }
                let categories = stickers.map(\.sticker.category).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                VStack(alignment: .leading, spacing: 18) {
                    if query.isEmpty {
                        Button { showingKeyboard = true } label: {
                            Label("Any Emoji", systemImage: "keyboard")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.roundedRectangle(radius: 8))
                        if !recent.isEmpty {
                            section("Recent", stickers: recent)
                        }
                    }
                    ForEach(categories, id: \.self) { category in
                        section(category, stickers: stickers.filter { $0.sticker.category == category }.map(\.ref))
                    }
                    if stickers.isEmpty && !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                    Link(destination: URL(string: "https://github.com/Marginally-Better-Apps/MB-Notes/blob/main/docs/PACKS.md")!) {
                        Label("Get More Stickers", systemImage: "shippingbox")
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                }
                .padding(20)
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Stickers")
            .navigationTitle("Stickers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismissKeyboard(); dismiss() } }
            }
            .background {
                // Off-screen field that brings up the system emoji keyboard.
                EmojiKeyboardField(isActive: $showingKeyboard) { emoji in
                    dismissKeyboard()
                    remember(ContentRef(packID: EmojiPack.id, itemID: emoji))
                    onEmoji(emoji)
                    dismiss()
                }
                .frame(width: 1, height: 1)
                .opacity(0.01)
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func section(_ title: String, stickers: [ContentRef]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 60), spacing: 10)], spacing: 10) {
                ForEach(stickers, id: \.self) { ref in
                    Button {
                        dismissKeyboard()
                        remember(ref)
                        onPick(ref)
                        dismiss()
                    } label: {
                        StickerView(ref: ref, catalog: app.catalog)
                            .frame(width: 52, height: 52)
                            .padding(6)
                            .background(.fill.quaternary, in: .rect(cornerRadius: Radius.tile))
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityLabel(Text(app.catalog.sticker(ref)?.name ?? ref.itemID))
                    .accessibilityIdentifier("sticker-choice-" + ref.rawValue)
                }
            }
        }
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func remember(_ ref: ContentRef) {
        var list = recent.filter { $0 != ref }
        list.insert(ref, at: 0)
        recentRaw = list.prefix(24).map(\.rawValue).joined(separator: "\n")
    }
}

/// A hidden text field that opens the system emoji keyboard and reports each emoji typed.
struct EmojiKeyboardField: UIViewRepresentable {
    @Binding var isActive: Bool
    var onEmoji: (String) -> Void

    func makeUIView(context: Context) -> EmojiTextField {
        let field = EmojiTextField()
        field.delegate = context.coordinator
        field.autocorrectionType = .no
        return field
    }

    func updateUIView(_ field: EmojiTextField, context: Context) {
        context.coordinator.parent = self
        if isActive, !field.isFirstResponder {
            field.becomeFirstResponder()
        } else if !isActive, field.isFirstResponder {
            field.resignFirstResponder()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: EmojiKeyboardField
        init(parent: EmojiKeyboardField) { self.parent = parent }

        func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let isEmoji = string.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmojiModifier || $0.value == 0xFE0F || $0.value == 0x200D }
            if isEmoji { parent.onEmoji(string) }
            return false
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            parent.isActive = false
        }
    }
}

/// Prefers the emoji keyboard; falls back to the default keyboard if it is disabled.
final class EmojiTextField: UITextField {
    override var textInputContextIdentifier: String? { "mbnotes.emoji" }

    override var textInputMode: UITextInputMode? {
        UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
    }
}
