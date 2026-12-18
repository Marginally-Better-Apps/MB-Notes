import NoteEngine
import NoteIntelligence
import SwiftUI

/// A compact glass bar for the active recording, post-processing, or playback.
struct RecordingBar: View {
    let recording: RecordingController
    var openTranscript: () -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(spacing: 12) {
            switch recording.state {
            case .starting:
                ProgressView().controlSize(.small)
                Text("Starting…").font(.subheadline)
                Spacer(minLength: 0)
            case .recording, .paused:
                captureControls
            case .processing(let message):
                ProgressView().controlSize(.small)
                Text(message).font(.subheadline).lineLimit(1)
                Spacer(minLength: 0)
            case .idle:
                if let id = recording.playingID, let summary = recording.recordings.first(where: { $0.id == id }) {
                    playbackControls(summary)
                }
            }
            Button(action: openTranscript) { Image(systemName: "text.quote").frame(width: 44, height: 44) }
                .accessibilityLabel("Show Transcript")
                .accessibilityIdentifier("recording-transcript")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private var captureControls: some View {
        HStack(spacing: 10) {
            RecordingDot(paused: recording.state == .paused)
            Text(Duration.seconds(recording.elapsed).formatted(.time(pattern: .hourMinuteSecond)))
                .font(.subheadline.weight(.semibold).monospacedDigit())
            if sizeClass != .compact {
                Waveform(levels: recording.levelHistory, paused: recording.state == .paused)
                    .frame(width: 80, height: 22)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(recording.state == .paused ? "Paused" : "Recording")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(recording.state == .paused ? .secondary : Color.red)
                Text(liveLine).font(.caption).lineLimit(1).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { recording.togglePause() } label: {
                Image(systemName: recording.state == .paused ? "record.circle" : "pause.fill").frame(width: 44, height: 44)
            }
            .accessibilityLabel(recording.state == .paused ? "Resume Recording" : "Pause Recording")
            .accessibilityIdentifier("recording-pause")
            Button { Task { await recording.stop() } } label: {
                Image(systemName: "stop.fill").frame(width: 44, height: 44).foregroundStyle(.red)
            }
            .accessibilityLabel("Stop Recording")
            .accessibilityIdentifier("recording-stop")
        }
    }

    private func playbackControls(_ summary: RecordingSummary) -> some View {
        HStack(spacing: sizeClass == .compact ? 4 : 10) {
            if sizeClass == .compact {
                Menu {
                    Button { recording.skip(-10) } label: { Label("Back 10 Seconds", systemImage: "gobackward.10") }
                    Button { recording.skip(10) } label: { Label("Forward 10 Seconds", systemImage: "goforward.10") }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                    .accessibilityLabel("Playback Options")
            } else {
                Button { recording.skip(-10) } label: { Image(systemName: "gobackward.10").frame(width: 44, height: 44) }
                    .accessibilityLabel("Back 10 Seconds")
            }
            Button { recording.togglePlay(summary) } label: {
                Image(systemName: recording.isPlaying ? "pause.fill" : "play.fill").frame(width: 44, height: 44)
            }
            .accessibilityLabel(recording.isPlaying ? "Pause" : "Play")
            if sizeClass != .compact {
                Button { recording.skip(10) } label: { Image(systemName: "goforward.10").frame(width: 44, height: 44) }
                    .accessibilityLabel("Forward 10 Seconds")
            }
            Slider(value: Binding(get: { recording.playbackTime }, set: { recording.seek(to: $0) }), in: 0...max(1, summary.duration))
                .accessibilityLabel("Playback Position")
            Text(Duration.seconds(recording.playbackTime).formatted(.time(pattern: .minuteSecond)))
                .font(.caption.monospacedDigit())
            Button { recording.stopPlayback() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
            .accessibilityLabel("Stop Playback")
        }
    }

    private var liveLine: String {
        if let notice = recording.transcriptionNotice { return notice }
        let finalized = recording.liveSegments.last?.text ?? ""
        let text = recording.volatileText.isEmpty ? finalized : recording.volatileText
        return text.isEmpty ? "Listening…" : text
    }
}

/// A red dot that pulses while recording and sits still while paused.
struct RecordingDot: View {
    let paused: Bool
    @State private var on = true

    var body: some View {
        Circle()
            .fill(paused ? Color.secondary : Color.red)
            .frame(width: 10, height: 10)
            .opacity(paused || on ? 1 : 0.3)
            .animation(paused ? nil : .easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: on)
            .onAppear { on.toggle() }
            .accessibilityHidden(true)
    }
}

/// Recent levels as thin bars that scroll by.
struct Waveform: View {
    let levels: [Float]
    var paused = false

    var body: some View {
        Canvas { context, size in
            let count = Int(size.width / 3)
            let slice = levels.suffix(count)
            for (i, level) in slice.enumerated() {
                let x = size.width - CGFloat(slice.count - i) * 3
                let h = max(2, CGFloat(level) * size.height)
                let rect = CGRect(x: x, y: (size.height - h) / 2, width: 2, height: h)
                context.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(paused ? .secondary : .red))
            }
        }
        .accessibilityHidden(true)
    }
}
