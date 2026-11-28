import Foundation

/// A show or movie available on at least one of our services.
struct Title: Identifiable, Hashable, Sendable {
    /// "tv-1438" / "movie-603" (TMDB IDs overlap between TV and movies).
    let id: String
    let tmdbID: Int
    let isMovie: Bool
    let name: String
    let year: String?
    /// Movie release date (shows use `latestSeasonDate`).
    let releaseDate: Date?
    let overview: String
    let poster: URL?
    let backdrop: URL?
    /// Movie length, or a show's typical episode length, in minutes.
    let runtime: Int?
    let seasons: Int?
    /// Most recent season that has started airing, and when it premiered.
    let latestSeason: Int?
    let latestSeasonDate: Date?
    let tmdbRating: Double?
    let imdbID: String?
    /// Our services that stream it, in our preferred order.
    let services: [StreamingService]
    var scores: CriticScores?

    /// "2h 12m" for movies, "~45 min episodes" for shows.
    var runtimeText: String? {
        guard let runtime else { return nil }
        if isMovie {
            return runtime >= 60 ? "\(runtime / 60)h \(runtime % 60)m" : "\(runtime)m"
        }
        return "~\(runtime) min episodes"
    }

    /// What "Newest" sorts by: the movie's release, or the latest season's premiere.
    var recencyDate: Date? {
        isMovie ? releaseDate : latestSeasonDate
    }

    /// "Released Mar 14, 2026" for movies.
    var releaseText: String? {
        guard isMovie, let releaseDate else { return nil }
        return "Released \(releaseDate.formatted(date: .abbreviated, time: .omitted))"
    }

    /// "Latest: Season 3 · Jun 2024".
    var latestSeasonText: String? {
        guard !isMovie, let season = latestSeason, let date = latestSeasonDate else { return nil }
        return "Latest: Season \(season) · \(date.formatted(.dateTime.month(.abbreviated).year()))"
    }

    /// When it would finish if started at `now` (the movie, or one episode).
    func finishTime(startingAt now: Date) -> Date? {
        runtime.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
    }
}

/// Critic and audience scores from OMDb.
struct CriticScores: Hashable, Codable, Sendable {
    var rottenTomatoes: Int?
    var metacritic: Int?
    var imdb: Double?

    var isEmpty: Bool { rottenTomatoes == nil && metacritic == nil && imdb == nil }
}
