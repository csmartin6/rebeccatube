import Foundation

/// The Movie Database API (themoviedb.org). Uses the read-access token from AppConfig.
struct TMDBClient: Sendable {
    let token: String
    var session: URLSession = .shared

    private static let base = "https://api.themoviedb.org/3"
    private static let images = "https://image.tmdb.org/t/p"

    /// One page of titles on our services matching the vibe, most popular first.
    func discover(isMovie: Bool, services: [StreamingService], vibe: Vibe, sort: SortOrder, page: Int) async throws -> (ids: [Int], totalPages: Int) {
        let providers = services.flatMap(\.tmdbProviderIDs).map(String.init).joined(separator: "|")
        var query: [String: String] = [
            "watch_region": "US",
            "with_watch_providers": providers,
            "with_watch_monetization_types": "flatrate",
            "sort_by": "popularity.desc",
            "vote_count.gte": isMovie ? "150" : "40",
            "include_adult": "false",
            "language": "en-US",
            "page": String(page),
        ]
        if isMovie { query["with_runtime.gte"] = "60" } // skip shorts
        if sort == .newest {
            let today = Self.dayString(Date())
            if isMovie {
                // Newest releases first; fewer votes required since new films have few.
                query["sort_by"] = "primary_release_date.desc"
                query["primary_release_date.lte"] = today
                query["vote_count.gte"] = "20"
            } else {
                // TMDB can't sort by latest season, so take popular shows with episodes
                // in the last two years; the app orders them by latest season date.
                query["air_date.gte"] = Self.dayString(Date().addingTimeInterval(-730 * 86_400))
                query["air_date.lte"] = today
                query["vote_count.gte"] = "10"
            }
        }
        if let genres = vibe.genres(isMovie: isMovie) { query["with_genres"] = genres }
        if let keywords = vibe.keywords { query["with_keywords"] = keywords }

        let response: DiscoverResponse = try await get("/discover/\(isMovie ? "movie" : "tv")", query)
        return (response.results.map(\.id), response.total_pages)
    }

    /// Shows and movies matching a name, best match first (first two pages).
    func search(_ text: String) async throws -> [TitleRef] {
        var refs: [TitleRef] = []
        var page = 1, totalPages = 1
        while page <= min(totalPages, 2) {
            let response: SearchResponse = try await get("/search/multi", [
                "query": text, "include_adult": "false", "language": "en-US", "page": String(page),
            ])
            totalPages = response.total_pages
            page += 1
            for item in response.results where item.media_type == "tv" || item.media_type == "movie" {
                let ref = TitleRef(id: item.id, isMovie: item.media_type == "movie")
                if !refs.contains(ref) { refs.append(ref) }
            }
        }
        return refs
    }

    /// Full details: runtime, IMDb ID and which of our services stream it.
    func title(id: Int, isMovie: Bool) async throws -> Title {
        let extras = isMovie ? "external_ids,watch/providers" : "external_ids,watch/providers,season/1"
        let d: Details = try await get("/\(isMovie ? "movie" : "tv")/\(id)", ["append_to_response": extras, "language": "en-US"])

        let flatrate = d.providers?.results["US"]?.flatrate ?? []
        let ours = Set(flatrate.compactMap { StreamingService.service(forProviderID: $0.provider_id) })
        let date = isMovie ? d.release_date : d.first_air_date

        return Title(
            id: "\(isMovie ? "movie" : "tv")-\(id)",
            tmdbID: id,
            isMovie: isMovie,
            name: (isMovie ? d.title : d.name) ?? "Untitled",
            year: date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
            releaseDate: isMovie ? date.flatMap(Self.parseDay) : nil,
            overview: d.overview ?? "",
            poster: d.poster_path.flatMap { URL(string: "\(Self.images)/w500\($0)") },
            backdrop: d.backdrop_path.flatMap { URL(string: "\(Self.images)/w1280\($0)") },
            runtime: isMovie ? d.runtime : d.typicalEpisodeRuntime,
            seasons: d.number_of_seasons,
            latestSeason: d.latestAiredSeason?.number,
            latestSeasonDate: d.latestAiredSeason?.date,
            tmdbRating: d.vote_average,
            imdbID: d.imdb_id ?? d.external_ids?.imdb_id,
            services: StreamingService.allCases.filter(ours.contains),
            scores: nil
        )
    }

    private static func dayFormatter() -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    static func parseDay(_ string: String) -> Date? { dayFormatter().date(from: string) }
    static func dayString(_ date: Date) -> String { dayFormatter().string(from: date) }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var components = URLComponents(string: Self.base + path)!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - TMDB JSON

private struct DiscoverResponse: Decodable {
    let results: [Item]
    let total_pages: Int
    struct Item: Decodable { let id: Int }
}

private struct SearchResponse: Decodable {
    let results: [Item]
    let total_pages: Int
    struct Item: Decodable {
        let id: Int
        let media_type: String // "tv", "movie" or "person"
    }
}

private struct Details: Decodable {
    let title: String?
    let name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let runtime: Int?
    let episode_run_time: [Int]?
    let number_of_seasons: Int?
    let vote_average: Double?
    let imdb_id: String?
    let external_ids: ExternalIDs?
    let providers: Providers?
    let season1: Season?
    let last_episode_to_air: Episode?
    let seasons: [SeasonSummary]?

    struct SeasonSummary: Decodable {
        let season_number: Int
        let air_date: String?
    }

    struct ExternalIDs: Decodable { let imdb_id: String? }
    struct Providers: Decodable { let results: [String: Region] }
    struct Region: Decodable { let flatrate: [Provider]? }
    struct Provider: Decodable { let provider_id: Int }
    struct Season: Decodable { let episodes: [Episode]? }
    struct Episode: Decodable { let runtime: Int? }

    enum CodingKeys: String, CodingKey {
        case title, name, overview, poster_path, backdrop_path, release_date, first_air_date, runtime,
             episode_run_time, number_of_seasons, vote_average, imdb_id, external_ids, last_episode_to_air, seasons
        case providers = "watch/providers"
        case season1 = "season/1"
    }

    /// The newest regular season (not specials) that has premiered.
    var latestAiredSeason: (number: Int, date: Date)? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return (seasons ?? [])
            .filter { $0.season_number > 0 }
            .compactMap { s in s.air_date.flatMap(formatter.date(from:)).map { (number: s.season_number, date: $0) } }
            .filter { $0.date <= Date() }
            .max { $0.number < $1.number }
    }

    /// Median season-1 episode length — the show-level field is often empty, and
    /// the latest episode can be a long finale.
    var typicalEpisodeRuntime: Int? {
        let lengths = (season1?.episodes ?? []).compactMap(\.runtime).filter { $0 > 0 }.sorted()
        if !lengths.isEmpty { return lengths[lengths.count / 2] }
        return episode_run_time?.first ?? last_episode_to_air?.runtime
    }
}
