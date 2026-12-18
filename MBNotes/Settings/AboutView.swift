import SwiftUI

struct AboutView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(theme.previewImage)
                        .resizable()
                        .frame(width: 96, height: 96)
                        .clipShape(.rect(cornerRadius: 96 * 0.2237, style: .continuous))
                    Text("MB Notes").font(.title2.weight(.semibold))
                    Text("Marginally better notes. Free and open source, for everyone.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.caption).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical)
            }
            Section("Open Source") {
                Link("Source Code on GitHub", destination: URL(string: "https://github.com/Marginally-Better-Apps/MB-Notes")!)
                Link("Make a Pack", destination: URL(string: "https://github.com/Marginally-Better-Apps/MB-Notes/blob/main/docs/PACKS.md")!)
                Text("MB Notes is released under the MIT License. Built-in papers, covers, and stickers were made for MB Notes and are public domain (CC0). Emoji are drawn by your device's system font.")
                    .font(.footnote)
            }
            Section {
                Link("Powered by Desert Ant Labs", destination: URL(string: "https://desertant.com")!)
                Text("Shape recognition, Voz transcription, Clear audio cleanup, Uhm filler detection, Gist tags, and Title suggestions use on-device models by Desert Ant Labs under the Desert Ant Labs Source-Available License. Their SDK sends an anonymous monthly-active-device count with no notes, audio, or other content.")
                    .font(.footnote)
                Text("Speaker labels use FluidAudio (Apache-2.0) with pyannote community models. Local language models run with MLX Swift (MIT) and come from Hugging Face under each model's own license.")
                    .font(.footnote)
            } header: {
                Text("Credits")
            }
            Section {
                Text("Your notes are plain files in the Files app under On My iPhone or iPad › MB Notes. Recordings, transcripts, and handwriting recognition stay on this device. AI features send note text only to the provider you choose, only when you use them.")
                    .font(.footnote)
            } header: {
                Text("Privacy")
            }
        }
        .navigationTitle("About")
    }
}
