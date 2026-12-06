import Foundation

/// How much time you have.
enum Length: String, CaseIterable, Identifiable, Sendable {
    case any = "Any"
    case halfHour = "~½ hour"
    case hour = "~1 hour"
    case movie = "Movie"

    var id: String { rawValue }
    var isMovie: Bool { self == .movie }

    /// Which kinds to search: false = shows, true = movies.
    var searchesMovies: [Bool] {
        switch self {
        case .any: [false, true]
        case .movie: [true]
        case .halfHour, .hour: [false]
        }
    }

    /// Whether a show's typical episode length roughly fits.
    func fits(episodeMinutes: Int?) -> Bool {
        switch self {
        case .any, .movie: return true
        case .halfHour: return (episodeMinutes ?? .max) <= 40
        case .hour: return (episodeMinutes ?? 0) > 40
        }
    }
}

/// The vibe: TMDB genres and/or keywords (any match).
enum Vibe: String, CaseIterable, Identifiable, Sendable {
    case anything = "Anything"
    case comedy = "Comedy"
    case drama = "Drama"
    case crime = "Crime"
    case trueCrime = "True Crime"
    case mystery = "Mystery"
    case period = "Period"
    case sciFi = "Sci-Fi & Fantasy"
    case feelGood = "Feel-Good"
    case action = "Action"
    case documentary = "Documentary"
    case animation = "Animation"
    case reality = "Reality"

    var id: String { rawValue }

    /// Pipe-separated TMDB genre IDs (OR), or nil.
    func genres(isMovie: Bool) -> String? {
        switch self {
        case .comedy: "35"
        case .drama: "18"
        case .crime: "80"
        case .mystery: "9648"
        case .sciFi: isMovie ? "878|14" : "10765"
        case .action: isMovie ? "28|12" : "10759"
        case .documentary: "99"
        case .animation: "16"
        case .reality: isMovie ? nil : "10764"
        case .anything, .trueCrime, .period, .feelGood: nil
        }
    }

    /// Pipe-separated TMDB keyword IDs (OR), or nil.
    var keywords: String? {
        switch self {
        // period drama, costume drama, historical fiction, historical
        case .period: "15060|195013|12995|15126"
        case .trueCrime: "33722"
        // feel good, feelgood
        case .feelGood: "383896|275276"
        default: nil
        }
    }

    /// Vibes that make sense for the chosen length.
    static func available(for length: Length) -> [Vibe] {
        allCases.filter { $0 != .reality || !length.isMovie }
    }

    /// Whether this vibe can be searched for movies (or shows).
    func applies(isMovie: Bool) -> Bool {
        self != .reality || !isMovie
    }
}

/// Result order.
enum SortOrder: String, CaseIterable, Identifiable, Sendable {
    case popular = "Popular"
    case newest = "Newest"

    var id: String { rawValue }
}

/// Minimum critic consensus.
///
/// OMDb has IMDb scores for everything, but Rotten Tomatoes and Metacritic
/// reliably only for movies.
enum CriticFilter: String, CaseIterable, Identifiable, Sendable {
    case any = "Any"
    case imdb75 = "IMDb 7.5+"
    case imdb8 = "IMDb 8+"
    case rottenTomatoes80 = "RT 80%+"
    case rottenTomatoes90 = "RT 90%+"
    case metacritic70 = "Metacritic 70+"
    case metacritic80 = "Metacritic 80+"

    var id: String { rawValue }

    func passes(_ scores: CriticScores?) -> Bool {
        switch self {
        case .any: return true
        case .imdb75: return (scores?.imdb ?? 0) >= 7.5
        case .imdb8: return (scores?.imdb ?? 0) >= 8
        case .rottenTomatoes80: return (scores?.rottenTomatoes ?? 0) >= 80
        case .rottenTomatoes90: return (scores?.rottenTomatoes ?? 0) >= 90
        case .metacritic70: return (scores?.metacritic ?? 0) >= 70
        case .metacritic80: return (scores?.metacritic ?? 0) >= 80
        }
    }

    /// Rotten Tomatoes and Metacritic are offered when movies are included.
    static func available(for length: Length) -> [CriticFilter] {
        length.searchesMovies.contains(true) ? allCases : [.any, .imdb75, .imdb8]
    }
}
