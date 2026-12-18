import NoteIntelligence
import SwiftUI

struct AISettingsView: View {
    @State private var ai = AIService.shared
    @State private var models: [String] = []
    @State private var loadingModels = false
    @State private var modelError: String?
    @State private var testResult: String?
    @State private var testingConnection = false
    @State private var testFailed = false

    var body: some View {
        Form {
            Section {
                Picker("Use", selection: $ai.backend) {
                    ForEach(AIBackend.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text(footer)
            }

            if ai.backend == .apple, let reason = AppleOnDeviceProvider.availability {
                Section { Label(reason, systemImage: "exclamationmark.triangle") }
            }

            if ai.backend == .local {
                Section {
                    NavigationLink("Choose and Download a Model") { ModelsView() }
                    LabeledContent("Model", value: ModelManager.shared.localModelID)
                } footer: {
                    Text("The model loads only while it's answering and unloads after a short idle period.")
                }
            }

            if ai.backend == .remote {
                Section("Provider") {
                    Picker("Preset", selection: Binding(get: { ai.presetID }, set: { id in
                        if let preset = ProviderPreset.all.first(where: { $0.id == id }) { ai.apply(preset) }
                        models = []
                    })) {
                        ForEach(ProviderPreset.all) { Text($0.name).tag($0.id) }
                    }
                    if let preset = ProviderPreset.all.first(where: { $0.id == ai.presetID }), let note = preset.note {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Base URL").font(.subheadline).foregroundStyle(.secondary)
                        TextField("https://api.example.com/v1", text: $ai.baseURL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Base URL")
                            .accessibilityIdentifier("ai-base-url")
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("API Key").font(.subheadline).foregroundStyle(.secondary)
                        SecureField("API Key", text: $ai.apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if let preset = ProviderPreset.all.first(where: { $0.id == ai.presetID }), let keyURL = preset.keyURL, let url = URL(string: keyURL) {
                        Link("Get a \(preset.name) Key", destination: url)
                    }
                }
                Section {
                    HStack {
                        TextField("Model", text: $ai.model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("ai-model")
                        Button {
                            Task { await loadModels() }
                        } label: {
                            if loadingModels { ProgressView() } else { Image(systemName: "arrow.clockwise") }
                        }
                        .accessibilityLabel("Load Models")
                        .accessibilityIdentifier("ai-load-models")
                        .disabled(loadingModels)
                    }
                    if !models.isEmpty {
                        Picker("Available Models", selection: $ai.model) {
                            ForEach(models, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    if let modelError {
                        Text(modelError).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Model")
                } footer: {
                    Text("Your key is stored in this device's keychain. Notes are sent to the provider only when you use an AI feature.")
                }
            }

            if ai.backend != .off {
                Section {
                    HStack {
                        Button("Test Connection") {
                            guard !testingConnection else { return }
                            testingConnection = true
                            testResult = nil
                            Task { await testConnection() }
                        }
                        .accessibilityIdentifier("ai-test")
                        .disabled(testingConnection)
                        Spacer()
                        if testingConnection { ProgressView().accessibilityLabel("Testing connection") }
                    }
                    if let testResult {
                        Text(testResult).font(.footnote).foregroundStyle(testFailed ? Color.red : Color.secondary)
                            .accessibilityIdentifier("ai-connection-result")
                    }
                }
            }
        }
        .accessibilityIdentifier("ai-settings-form")
        .navigationTitle("AI")
    }

    private var footer: String {
        switch ai.backend {
        case .off: return "AI features stay hidden until you choose a provider."
        case .apple: return "Runs privately on this device with Apple Intelligence. Free."
        case .local: return "Runs a small open model from Hugging Face on this device. Private and offline once downloaded."
        case .remote: return "Bring your own key for OpenAI, OpenRouter, Anthropic, Gemini, Groq, or any OpenAI-compatible server, including Ollama or LM Studio on your computer."
        }
    }

    private func loadModels() async {
        guard !loadingModels else { return }
        loadingModels = true
        defer { loadingModels = false }
        modelError = nil
        do {
            models = try await ai.availableRemoteModels()
            if models.isEmpty { modelError = "The provider returned no models." }
        } catch {
            modelError = error.localizedDescription
        }
    }

    private func testConnection() async {
        defer { testingConnection = false }
        testFailed = false
        guard let provider = ai.provider else {
            testFailed = true
            testResult = "Choose an available AI provider."
            return
        }
        do {
            let reply = try await provider.complete([AIMessage(.user, "Reply with one short, friendly sentence confirming you work.")])
            testResult = reply.isEmpty ? "Connected." : reply
        } catch {
            testFailed = true
            testResult = error.localizedDescription
        }
    }
}
