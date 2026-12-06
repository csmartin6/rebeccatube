import Foundation
import Observation

/// Finds shows and movies by name, keeping those on our services.
@Observable
@MainActor
final class SearchModel {
    enum Phase: Equatable {
        case idle, searching, done
        /// TMDB knows matching titles, but none are on our services.
        case notOnOurServices
        case failed
    }

    var query = ""
    private(set) var titles: [Title] = []
    private(set) var phase: Phase = .idle

    private let loader = TitleLoader(tmdb: TMDBClient(token: AppConfig.tmdbReadToken))

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Runs from `.task(id:)`, which cancels it when the query changes, so only the
    /// latest search ever updates the results.
    func search() async {
        let text = trimmedQuery
        guard text.count >= 2 else {
            titles = []
            phase = .idle
            return
        }
        // Wait for a pause in typing.
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        phase = .searching
        do {
            let refs = try await loader.tmdb.search(text)
            let available = await loader.details(for: refs).filter { !$0.services.isEmpty }
            let scored = await loader.withScores(available)
            guard !Task.isCancelled else { return }
            titles = scored
            phase = scored.isEmpty && !refs.isEmpty ? .notOnOurServices : .done
        } catch {
            guard !Task.isCancelled else { return }
            titles = []
            phase = .failed
        }
    }
}
