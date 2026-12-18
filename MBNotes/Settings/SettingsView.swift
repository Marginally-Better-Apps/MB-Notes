import NoteEngine
import NoteIntelligence
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage(AppearancePreference.storageKey) private var appearanceID = AppearancePreference.system.rawValue
    @AppStorage(AppTheme.matchIconKey) private var matchIcon = true
    @AppStorage("pageSize") private var pageSize = "letter"
    @AppStorage("pageScrollAxis") private var pageScrollAxis = "horizontal"
    @AppStorage("fingerDrawing") private var fingerDrawing = !UIPencilInteraction.prefersPencilOnlyDrawing
    @AppStorage("shapeSnapping") private var shapeSnapping = true
    @AppStorage("tapUndoGestures") private var tapUndoGestures = true
    @AppStorage("liveTranscription") private var liveTranscription = true
    @AppStorage("process.retranscribe") private var retranscribe = true
    @AppStorage("process.speakers") private var speakers = true
    @AppStorage("process.fillers") private var fillers = true
    @AppStorage("process.clean") private var cleanAudio = false
    @AppStorage("playCleanAudio") private var playCleanAudio = true
    @State private var models = ModelManager.shared
    @State private var iconError: String?

    var body: some View {
        Form {
            Section("Appearance") {
                NavigationLink { ThemePicker(onIconError: { iconError = $0 }) } label: {
                    HStack {
                        Label("Theme", systemImage: "paintpalette")
                        Spacer()
                        Circle().fill(theme.accent).frame(width: 18, height: 18)
                        Text(theme.name).foregroundStyle(.secondary)
                    }
                }
                Picker(selection: $appearanceID) {
                    ForEach(AppearancePreference.allCases) { Text($0.title).tag($0.rawValue) }
                } label: {
                    Label("Appearance", systemImage: "circle.lefthalf.filled")
                }
                Toggle(isOn: $matchIcon) { Label("Match App Icon to Theme", systemImage: "app") }
                    .accessibilityIdentifier("settings-match-icon")
                    .onChange(of: matchIcon) {
                        guard matchIcon else { return }
                        theme.applyIconIfNeeded { error in
                            Task { @MainActor in iconError = error?.localizedDescription }
                        }
                    }
            }

            Section {
                Picker(selection: $pageScrollAxis) {
                    Text("Side by Side").tag("horizontal")
                    Text("Continuous").tag("vertical")
                } label: {
                    Label("Pages", systemImage: "rectangle.portrait.on.rectangle.portrait")
                }
                Picker(selection: $pageSize) {
                    Text("Letter").tag("letter")
                    Text("A4").tag("a4")
                    Text("A5").tag("a5")
                } label: {
                    Label("New Page Size", systemImage: "doc")
                }
                Toggle(isOn: $fingerDrawing) { Label("Draw with Finger", systemImage: "hand.draw") }
                Toggle(isOn: $shapeSnapping) { Label("Snap Shapes", systemImage: "square.on.circle") }
            } header: {
                Text("Writing")
            } footer: {
                Text("With Snap Shapes on, draw a shape and pause before lifting to turn it into a clean line, arrow, polygon, or ellipse.")
            }

            Section {
                Toggle(isOn: $tapUndoGestures) { Label("Tap to Undo and Redo", systemImage: "hand.tap") }
            } header: {
                Text("Gestures")
            } footer: {
                Text("Tap with two fingers to undo and three to redo. Double-tap with a finger to zoom. Pinch to zoom anywhere.")
            }

            Section {
                Toggle(isOn: $liveTranscription) { Label("Live Transcript", systemImage: "text.bubble") }
                modelToggle("Improve Transcript Afterward", systemImage: "text.badge.checkmark", isOn: $retranscribe, model: .voz)
                modelToggle("Label Speakers", systemImage: "person.2", isOn: $speakers, model: .diarizer)
                modelToggle("Find Filler Words", systemImage: "scissors", isOn: $fillers, model: .uhm)
                modelToggle("Clean Up Audio", systemImage: "wand.and.sparkles", isOn: $cleanAudio, model: .clear)
                Toggle(isOn: $playCleanAudio) { Label("Play Cleaned-Up Audio", systemImage: "speaker.wave.2") }
            } header: {
                Text("Recording")
            } footer: {
                Text("Live transcripts use Apple's on-device speech recognition. The other steps run after you stop, using the on-device models below. Recordings never leave your device.")
            }

            Section("Intelligence") {
                NavigationLink { AISettingsView() } label: { Label("AI", systemImage: "sparkles") }
                    .accessibilityIdentifier("settings-ai")
                NavigationLink { ModelsView() } label: { Label("On-Device Models", systemImage: "cpu") }
            }

            Section("Content") {
                NavigationLink { PacksView() } label: { Label("Packs", systemImage: "shippingbox") }
                    .accessibilityIdentifier("settings-packs")
            }

            Section {
                NavigationLink { AboutView() } label: { Label("About MB Notes", systemImage: "info.circle") }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismiss() } }
        }
        .alert("Couldn't Change App Icon", isPresented: Binding(get: { iconError != nil }, set: { if !$0 { iconError = nil } })) {
            Button("OK", role: .cancel) { iconError = nil }
        } message: { Text(iconError ?? "") }
    }

    /// A feature toggle that reads as off when its model is turned off, rather than a second switch.
    private func modelToggle(_ title: String, systemImage: String, isOn: Binding<Bool>, model: OnDeviceModel) -> some View {
        let available = models.isEnabled(model)
        return Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Label(title, systemImage: systemImage)
                if !available {
                    Text("\(model.name) is turned off in On-Device Models").font(.caption).foregroundStyle(.secondary)
                } else if !models.phase(model).isReady {
                    Text("Downloads \(model.name) when first needed").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(!available)
    }
}
