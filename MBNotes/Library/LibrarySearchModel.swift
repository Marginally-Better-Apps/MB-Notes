import Foundation
import NoteEngine
import Observation

/// Owns debouncing, cancellation, and the visible state of a library search.
@MainActor
@Observable
final class LibrarySearchModel {
    private(set) var results: [SearchResult] = []
    private(set) var phase = LibrarySearchPhase.idle

    func search(_ query: String, in library: LibraryStore, folder: URL?) async {
        results = []
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { phase = .idle; return }
        phase = .searching
        do {
            try await Task.sleep(for: .milliseconds(250))
            try Task.checkCancellation()
            let search = Task.detached(priority: .userInitiated) { try await SearchIndex.search(needle, in: library, folder: folder) }
            let matches = try await withTaskCancellationHandler {
                try await search.value
            } onCancel: { search.cancel() }
            try Task.checkCancellation()
            results = matches
            phase = .finished
        } catch is CancellationError {
            // A newer query owns the visible state.
        } catch {
            if !Task.isCancelled { phase = .failed(error.localizedDescription) }
        }
    }
}
