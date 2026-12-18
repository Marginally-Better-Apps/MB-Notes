import NoteEngine
import NoteIntelligence
import SwiftUI

/// Summaries and questions about the open note, using the provider chosen in Settings.
struct AIPanel: View {
    let model: EditorModel
    @State private var ai = AIService.shared
    @State private var history: [AIMessage] = []
    @State private var streaming = ""
    @State private var question = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    @State private var activeRequestID: UUID?
    @State private var showingSettings = false
    @State private var status = "Reading note…"
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !ai.isConfigured {
                ContentUnavailableView {
                    Label("AI Is Off", systemImage: "sparkles")
                } description: {
                    Text("Choose Apple Intelligence, an on-device model, or your own API provider.")
                } actions: {
                    Button("Set Up AI") { showingSettings = true }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("ai-setup")
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack {
                                Label(ai.provider?.displayName ?? "", systemImage: ai.backend == .remote ? "network" : "lock.shield")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if !history.isEmpty {
                                    Button("Clear") { history = []; streaming = "" }
                                        .font(.caption)
                                        .frame(minHeight: 44)
                                        .disabled(isWorking)
                                        .accessibilityIdentifier("ai-clear")
                                }
                            }
                            if history.isEmpty && streaming.isEmpty {
                                suggestions
                            }
                            ForEach(Array(history.enumerated()), id: \.offset) { _, message in
                                bubble(message.content, mine: message.role == .user)
                            }
                            if !streaming.isEmpty {
                                bubble(streaming, mine: false)
                            }
                            if isWorking && streaming.isEmpty {
                                ProgressView(status).frame(maxWidth: .infinity)
                            }
                            if let error {
                                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("ai-error")
                            }
                            Color.clear.frame(height: 1).id("end")
                        }
                        .padding()
                    }
                    .onChange(of: streaming) { proxy.scrollTo("end", anchor: .bottom) }
                }
                inputBar
            }
        }
        .onDisappear(perform: cancelRequest)
        .sheet(isPresented: $showingSettings) {
            NavigationStack {
                AISettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showingSettings = false }
                                .accessibilityIdentifier("ai-settings-done")
                        }
                    }
            }
        }
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Ask About This Note").font(.headline).padding(.bottom, 4)
            ForEach(["Summarize this note", "Make flashcards from this note", "What should I review before the exam?", "Explain the hardest idea simply"], id: \.self) { prompt in
                Button {
                    if prompt == "Summarize this note" { summarize() } else { send(prompt) }
                } label: {
                    HStack {
                        Text(prompt)
                        Spacer()
                        Image(systemName: "arrow.up.circle").foregroundStyle(.tint)
                    }
                    .padding(.vertical, 10)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }

    private var inputBar: some View {
        HStack {
            TextField("Ask a question", text: $question, axis: .vertical)
                .lineLimit(1...4)
                .focused($inputFocused)
                .accessibilityIdentifier("ai-question")
                .onSubmit { send(question) }
            if isWorking {
                Button { task?.cancel() } label: { Image(systemName: "stop.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .accessibilityLabel("Stop")
                    .accessibilityIdentifier("ai-stop")
            } else {
                Button { send(question) } label: { Image(systemName: "arrow.up.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Send")
                    .accessibilityIdentifier("ai-send")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
                .textSelection(.enabled)
            if !mine, !isWorking || text != streaming {
                Button {
                    addToNote(text)
                } label: {
                    Label("Add as Page", systemImage: "plus.rectangle.portrait").font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 8))
                .controlSize(.small)
                .accessibilityLabel("Add to Note")
                .accessibilityIdentifier("ai-add-page")
            }
        }
        .padding(mine ? 12 : 0)
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .background(mine ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
    }

    private func summarize() {
        run(label: "Summarize this note") {
            ai.summarize(noteTitle: model.manifest.title, context: try await context())
        }
    }

    private func send(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isWorking, !trimmed.isEmpty else { return }
        question = ""
        let prior = history
        run(label: trimmed) {
            ai.ask(trimmed, noteTitle: model.manifest.title, context: try await context(), history: prior)
        }
    }

    private func context() async throws -> String {
        try Task.checkCancellation()
        model.save()
        status = "Reading note…"
        await model.recognizeAll()
        try Task.checkCancellation()
        status = "Asking \(ai.provider?.displayName ?? "AI")…"
        return model.noteContext()
    }

    private func cancelRequest() {
        task?.cancel()
        task = nil
        activeRequestID = nil
        streaming = ""
        isWorking = false
    }

    private func run(label: String, stream: @escaping () async throws -> AsyncThrowingStream<String, Error>) {
        guard !isWorking else { return }
        question = ""
        inputFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        error = nil
        history.append(AIMessage(.user, label))
        isWorking = true
        streaming = ""
        let requestID = UUID()
        activeRequestID = requestID
        task = Task {
            do {
                try Task.checkCancellation()
                let response = try await stream()
                try Task.checkCancellation()
                for try await chunk in response {
                    try Task.checkCancellation()
                    guard activeRequestID == requestID else { return }
                    streaming += chunk
                }
                try Task.checkCancellation()
                guard activeRequestID == requestID else { return }
                if !streaming.isEmpty { history.append(AIMessage(.assistant, streaming)) }
            } catch {
                guard activeRequestID == requestID else { return }
                // Stop keeps the partial answer. Disappearance invalidates the
                // request above, so a dismissed panel cannot publish an answer.
                if Task.isCancelled || error is CancellationError {
                    if !streaming.isEmpty { history.append(AIMessage(.assistant, streaming)) }
                } else {
                    self.error = error.localizedDescription
                }
            }
            guard activeRequestID == requestID else { return }
            streaming = ""
            isWorking = false
            activeRequestID = nil
            task = nil
        }
    }

    /// Adds the answer to a new page as a text box.
    private func addToNote(_ text: String) {
        let plain = (try? AttributedString(markdown: text)).map { String($0.characters) } ?? text
        model.addPage(after: model.currentPageIndex)
        let index = model.currentPageIndex
        let size = model.manifest.pages[index].size
        var style = model.textStyle
        style.fontSize = 14
        model.addElement(.text(plain, frame: Rect(x: 72, y: 72, width: size.width - 120, height: size.height - 120), style: style), toPage: index)
        model.flash("Added to page \(index + 1)")
    }
}
