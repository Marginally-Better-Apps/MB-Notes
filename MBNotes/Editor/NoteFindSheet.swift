import NoteEngine
import SwiftUI

struct NoteFindSheet: View {
    let model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var matches: [NoteFindMatch] = []
    @State private var searching = false
    @State private var recognitionReady = false

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Find typed text, handwriting, and document text in this note.")
                        .foregroundStyle(.secondary)
                } else if searching {
                    ProgressView("Searching")
                } else if matches.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Section(matches.count == 200 ? "First 200 Matches" : "\(matches.count) Matches") {
                        ForEach(matches) { match in
                            Button {
                                model.showFindMatch(match)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Page \(match.pageIndex + 1) · \(match.source.rawValue)").font(.subheadline).foregroundStyle(.secondary)
                                    Text(match.snippet).foregroundStyle(.primary).lineLimit(3)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("note-find-result-\(match.pageIndex + 1)-\(match.source.rawValue.lowercased())-\(match.occurrence)")
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Find in Note")
            .navigationTitle("Find in Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", role: .confirm) { dismiss() }.accessibilityIdentifier("note-find-done") } }
            .task {
                await model.recognizeAll()
                guard !Task.isCancelled else { return }
                recognitionReady = true
            }
            .task(id: SearchRequest(query: query, recognitionReady: recognitionReady)) {
                guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { matches = []; searching = false; return }
                searching = true
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                let result = await model.findMatches(query: query)
                guard !Task.isCancelled else { return }
                matches = result
                searching = false
            }
        }
    }

    private struct SearchRequest: Equatable {
        let query: String
        let recognitionReady: Bool
    }
}
