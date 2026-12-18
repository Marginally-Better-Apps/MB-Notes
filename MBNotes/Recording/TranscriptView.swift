import NoteEngine
import NoteIntelligence
import SwiftUI

/// A transcript with speaker colors, filters, and tap-to-seek.
struct TranscriptView: View {
    let recording: RecordingController
    let summary: RecordingSummary
    @State private var editingSpeaker: Transcript.Speaker?
    @State private var speakerName = ""
    @State private var renaming = false
    @State private var title = ""
    @State private var confirmDelete = false

    var body: some View {
        let transcript = recording.transcript(for: summary)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading) {
                    Text(summary.title).font(.headline)
                    Text("\(summary.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(Duration.seconds(summary.duration).formatted(.time(pattern: .minuteSecond)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { recording.togglePlay(summary) } label: {
                    Image(systemName: recording.playingID == summary.id && recording.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                Menu {
                    Button { title = summary.title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                    Toggle("Replay Ink While Playing", isOn: Binding(get: { recording.replayInk }, set: { recording.replayInk = $0 }))
                    Toggle("Skip Filler Words", isOn: Binding(get: { recording.skipFillers }, set: { recording.skipFillers = $0 }))
                    Picker("Speed", selection: Binding(get: { recording.playbackRate }, set: { recording.playbackRate = $0 })) {
                        ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text("\($0.formatted())×").tag($0) }
                    }
                    Button { Task { await recording.process(summary) } } label: { Label("Improve with On-Device Models", systemImage: "wand.and.sparkles") }
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Recording", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis.circle").frame(width: 36, height: 36)
                }
            }
            .padding(.horizontal)

            if let transcript, !transcript.speakers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(transcript.speakers) { speaker in
                            let hidden = transcript.hiddenSpeakers.contains(speaker.id)
                            Button {
                                recording.toggleSpeakerHidden(speaker.id, in: summary)
                            } label: {
                                Label(speaker.name, systemImage: hidden ? "eye.slash" : "person.wave.2.fill")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .foregroundStyle(hidden ? .secondary : Color.white)
                                    .background(hidden ? Color.secondary.opacity(0.15) : Color(hex: speaker.color), in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Rename Speaker") { speakerName = speaker.name; editingSpeaker = speaker }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                Text("Tap a speaker to hide them from the transcript, search, and AI. Hold to rename.")
                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal)
            }

            if let transcript {
                transcriptList(transcript)
            } else {
                ContentUnavailableView("No Transcript", systemImage: "text.badge.xmark", description: Text("Transcription wasn't available for this recording."))
            }
        }
        .alert("Rename Speaker", isPresented: Binding(get: { editingSpeaker != nil }, set: { if !$0 { editingSpeaker = nil } })) {
            TextField("Name", text: $speakerName)
            Button("Cancel", role: .cancel) {}
            Button("Save") { if let s = editingSpeaker { recording.renameSpeaker(s.id, to: speakerName, in: summary) } }
        }
        .alert("Rename Recording", isPresented: $renaming) {
            TextField("Title", text: $title)
            Button("Cancel", role: .cancel) {}
            Button("Save") { recording.rename(summary, to: title) }
        }
        .confirmationDialog("Delete “\(summary.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Recording", role: .destructive) { recording.delete(summary) }
        } message: {
            Text("The audio and transcript are removed from this note.")
        }
    }

    private func transcriptList(_ transcript: Transcript) -> some View {
        let speakers = Dictionary(uniqueKeysWithValues: transcript.speakers.map { ($0.id, $0) })
        let visible = transcript.segments.filter { $0.speaker.map { !transcript.hiddenSpeakers.contains($0) } ?? true }
        let playing = recording.playingID == summary.id
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if visible.isEmpty {
                        Text(transcript.segments.isEmpty ? "No speech was transcribed." : "Every speaker is hidden.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visible) { segment in
                        let active = playing && recording.playbackTime >= segment.start && recording.playbackTime < segment.end
                        Button {
                            recording.play(summary, from: segment.start)
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Text(Duration.seconds(segment.start).formatted(.time(pattern: .minuteSecond)))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    if let id = segment.speaker, let speaker = speakers[id] {
                                        Text(speaker.name).font(.caption.weight(.bold)).foregroundStyle(Color(hex: speaker.color))
                                    }
                                    Text(highlighted(segment, active: active)).multilineTextAlignment(.leading)
                                }
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(active ? Color.accentColor.opacity(0.12) : Color.clear, in: .rect(cornerRadius: Radius.tile))
                        }
                        .buttonStyle(.plain)
                        .id(segment.id)
                    }
                }
                .padding(.horizontal)
            }
            .onChange(of: activeSegmentID(visible)) { _, id in
                if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func activeSegmentID(_ segments: [Transcript.Segment]) -> UUID? {
        guard recording.playingID == summary.id else { return nil }
        return segments.first { recording.playbackTime >= $0.start && recording.playbackTime < $0.end }?.id
    }

    /// Bolds the word being spoken.
    private func highlighted(_ segment: Transcript.Segment, active: Bool) -> AttributedString {
        guard active, !segment.words.isEmpty else { return AttributedString(segment.text) }
        var result = AttributedString()
        for (index, word) in segment.words.enumerated() {
            var piece = AttributedString(word.text)
            if recording.playbackTime >= word.start && recording.playbackTime < word.end {
                piece.font = .body.bold()
                piece.foregroundColor = .accentColor
            }
            result += piece
            if index < segment.words.count - 1 { result += AttributedString(" ") }
        }
        return result
    }
}
