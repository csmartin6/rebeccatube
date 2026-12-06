import Foundation

/// Turns TMDB search results into full titles with critic scores.
struct TitleLoader: Sendable {
    let tmdb: TMDBClient

    /// Details for each result, in the same order; ones that fail to load are dropped.
    func details(for refs: [TitleRef]) async -> [Title] {
        await withTaskGroup(of: (Int, Title?).self) { group in
            for (index, ref) in refs.enumerated() {
                group.addTask { (index, try? await tmdb.title(id: ref.id, isMovie: ref.isMovie)) }
            }
            var results: [(Int, Title)] = []
            for await (index, title) in group {
                if let title { results.append((index, title)) }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    func withScores(_ titles: [Title]) async -> [Title] {
        await withTaskGroup(of: (Int, CriticScores?).self) { group in
            for (index, title) in titles.enumerated() {
                guard let imdbID = title.imdbID else { continue }
                group.addTask { (index, await OMDbClient.shared.scores(imdbID: imdbID)) }
            }
            var scored = titles
            for await (index, scores) in group { scored[index].scores = scores }
            return scored
        }
    }
}

/// A show or movie by TMDB ID.
struct TitleRef: Hashable, Sendable {
    let id: Int
    let isMovie: Bool
}

/// A search result before its details are loaded.
struct NamedTitle: Sendable {
    let ref: TitleRef
    let name: String
    /// TMDB vote count: how well known it is.
    let votes: Int
}
