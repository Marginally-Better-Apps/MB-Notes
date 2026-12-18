import NoteEngine
import NoteIntelligence
import SwiftUI

enum InspectorTab: String, CaseIterable, Identifiable {
    case recordings, ai
    var id: String { rawValue }
    var title: String { self == .recordings ? "Recordings" : "AI" }
    var systemImage: String { self == .recordings ? "waveform" : "sparkles" }
}

/// The side panel: recordings with transcripts, and AI help for the note.
struct NoteInspector: View {
    let model: EditorModel
    @Binding var tab: InspectorTab
    var onClose: () -> Void

    var body: some View {
        Group {
            switch tab {
            case .recordings: RecordingsPanel(model: model)
            case .ai: AIPanel(model: model)
            }
        }
        .safeAreaInset(edge: .top) {
            // Keep panel switching and dismissal together above the panel's scroll content.
            HStack(spacing: 12) {
                Picker("Panel", selection: $tab) {
                    ForEach(InspectorTab.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Button("Done", action: onClose)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("inspector-done")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}

struct RecordingsPanel: View {
    let model: EditorModel
    @State private var selected: UUID?

    private var recording: RecordingController { model.recording }

    var body: some View {
        if recording.state.isCapturing {
            LiveTranscriptView(recording: recording)
        } else if let summary = recording.recordings.first(where: { $0.id == selected }) ?? recording.recordings.last {
            VStack(spacing: 0) {
                if recording.recordings.count > 1 {
                    Picker("Recording", selection: Binding(get: { summary.id }, set: { selected = $0 })) {
                        ForEach(recording.recordings) { Text($0.title).tag($0.id) }
                    }
                    .padding(.horizontal)
                }
                TranscriptView(recording: recording, summary: summary)
            }
        } else {
            ContentUnavailableView {
                Label("No Recordings", systemImage: "waveform")
            } description: {
                Text("Record audio while taking notes. Playback follows the ink you wrote at each moment.")
            } actions: {
                Button { Task { await recording.start() } } label: { Label("Record", systemImage: "record.circle") }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("recordings-start")
                    .disabled(recording.state != .idle)
            }
        }
    }
}

struct LiveTranscriptView: View {
    let recording: RecordingController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let notice = recording.transcriptionNotice {
                        Label(notice, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(recording.liveSegments) { segment in
                        Text(segment.text).id(segment.id)
                    }
                    if !recording.volatileText.isEmpty {
                        Text(recording.volatileText).foregroundStyle(.secondary).id("volatile")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .onChange(of: recording.liveSegments.count) {
                withAnimation { proxy.scrollTo(recording.liveSegments.last?.id, anchor: .bottom) }
            }
        }
    }
}
