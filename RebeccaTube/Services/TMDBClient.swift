import Foundation

/// The Movie Database API (themoviedb.org). Uses the read-access token from AppConfig.
struct TMDBClient: Sendable {
    let token: String
    var session: URLSession = .shared

    private static let base = "https://api.themoviedb.org/3"
    private static let images = "https://image.tmdb.org/t/p"

    /// One page of titles on our services matching the vibe, most popular first.
    func discover(isMovie: Bool, services: [StreamingService], vibe: Vibe, sort: SortOrder, page: Int) async throws -> (ids: [Int], totalPages: Int) {
        var query = discoverQuery(isMovie: isMovie, services: services, sort: sort, page: page)
        if let genres = vibe.genres(isMovie: isMovie) { query["with_genres"] = genres }
        if let keywords = vibe.keywords { query["with_keywords"] = keywords }

        let response: DiscoverResponse = try await get("/discover/\(isMovie ? "movie" : "tv")", query)
        return (response.results.map(\.id), response.total_pages)
    }

    private func discoverQuery(isMovie: Bool, services: [StreamingService], sort: SortOrder, page: Int) -> [String: String] {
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
        return query
    }

    /// Shows and movies matching a name, best match first (first two pages).
    func search(_ text: String) async throws -> [NamedTitle] {
        var titles: [NamedTitle] = []
        var page = 1, totalPages = 1
        while page <= min(totalPages, 2) {
            let response: ItemsResponse = try await get("/search/multi", [
                "query": text, "include_adult": "false", "language": "en-US", "page": String(page),
            ])
            totalPages = response.total_pages ?? 1
            page += 1
            for item in response.results {
                guard let ref = item.ref, !titles.contains(where: { $0.ref == ref }) else { continue }
                titles.append(NamedTitle(ref: ref, name: item.title ?? item.name ?? "", votes: item.vote_count ?? 0))
            }
        }
        return titles
    }

    /// The person with exactly this name, if TMDB has one who's reasonably well known.
    func person(named name: String) async throws -> (id: Int, name: String)? {
        guard name.contains(" ") else { return nil } // "cher" is likelier to be part of a title
        let response: ItemsResponse = try await get("/search/person", ["query": name, "include_adult": "false"])
        return response.results.first { SearchIdea.words(in: $0.name ?? "").joined(separator: " ") == name && $0.profile_path != nil }
            .map { ($0.id, $0.name ?? name) }
    }

    /// The topic tag with this name, also trying the singular ("vampires" → "vampire").
    func keyword(matching word: String) async throws -> (ids: String, name: String)? {
        let forms = [word] + (word.hasSuffix("s") ? [String(word.dropLast())] : [])
        var ids: [String] = [], name: String?
        for form in forms where form.count >= 3 {
            let response: ItemsResponse = try await get("/search/keyword", ["query": form])
            if let match = response.results.first(where: { SearchIdea.words(in: $0.name ?? "").joined(separator: " ") == form }) {
                ids.append(String(match.id))
                name = name ?? match.name
            }
        }
        return name.map { (ids.joined(separator: "|"), $0) }
    }

    /// What a person acted in or directed, best known first, narrowed to the request.
    func credits(of person: Int, matching idea: SearchIdea) async throws -> [TitleRef] {
        let credits: CreditsResponse = try await get("/person/\(person)/combined_credits", ["language": "en-US"])
        let guestSpots: Set<Int> = [10763, 10764, 10767] // news, reality, talk shows
        let made = credits.cast.filter { !($0.character ?? "").contains("Self") }
            + credits.crew.filter { $0.job == "Director" || $0.job == "Creator" }
        var seen = Set<TitleRef>()
        return made
            .filter { item in
                let genres = Set(item.genre_ids ?? [])
                guard let ref = item.ref, idea.searchesMovies.contains(ref.isMovie), genres.isDisjoint(with: guestSpots) else { return false }
                if let years = idea.years {
                    guard let year = Int((item.release_date ?? item.first_air_date ?? "").prefix(4)), years.contains(year) else { return false }
                }
                return idea.themes.allSatisfy { theme in
                    let wanted = (ref.isMovie ? theme.movieGenres : theme.tvGenres).split(separator: "|").compactMap { Int($0) }
                    return wanted.isEmpty || !genres.isDisjoint(with: wanted)
                }
            }
            .sorted { ($0.vote_count ?? 0) > ($1.vote_count ?? 0) }
            .compactMap(\.ref)
            .filter { seen.insert($0).inserted }
            .prefix(60).map { $0 }
    }

    /// Titles TMDB recommends to people who liked this one.
    func recommendations(for ref: TitleRef) async throws -> [TitleRef] {
        var refs: [TitleRef] = []
        for page in 1...3 {
            let response: ItemsResponse = try await get("/\(ref.isMovie ? "movie" : "tv")/\(ref.id)/recommendations", ["language": "en-US", "page": String(page)])
            refs += response.results.compactMap { $0.ref ?? TitleRef(id: $0.id, isMovie: ref.isMovie) }
            if page >= response.total_pages ?? 1 { break }
        }
        return refs
    }

    /// One page of titles for a plain-English request; empty if it can't apply to this kind.
    func discover(_ idea: SearchIdea, isMovie: Bool, extraKeywords: String?, page: Int) async throws -> [TitleRef] {
        let services = idea.services.isEmpty ? StreamingService.allCases : idea.services
        var query = discoverQuery(isMovie: isMovie, services: services, sort: idea.newest ? .newest : .popular, page: page)

        var genres: [String] = [], keywords: [String] = []
        for theme in idea.themes {
            let genre = isMovie ? theme.movieGenres : theme.tvGenres
            let keyword = isMovie ? theme.movieKeywords : theme.tvKeywords
            if genre.isEmpty && keyword.isEmpty { return [] } // e.g. reality movies
            if !genre.isEmpty { genres.append(genre) }
            if !keyword.isEmpty { keywords.append(keyword) }
        }
        if let extraKeywords { keywords.append(extraKeywords) }
        if !genres.isEmpty { query["with_genres"] = Self.allOf(genres) }
        if !keywords.isEmpty {
            query["with_keywords"] = Self.allOf(keywords)
            query["vote_count.gte"] = "20" // tagged titles are scarcer
        }
        if let years = idea.years {
            let field = isMovie ? "primary_release_date" : "first_air_date"
            query["\(field).gte"] = "\(years.lowerBound)-01-01"
            query["\(field).lte"] = min("\(years.upperBound)-12-31", Self.dayString(Date()))
        }
        let response: ItemsResponse = try await get("/discover/\(isMovie ? "movie" : "tv")", query)
        return response.results.map { TitleRef(id: $0.id, isMovie: isMovie) }
    }

    /// TMDB can match any ("a|b") or all ("a,b") but not a mix, so when several things
    /// are asked for, use the main ID of each.
    private static func allOf(_ groups: [String]) -> String {
        groups.count == 1 ? groups[0] : groups.map { $0.split(separator: "|").first.map(String.init) ?? $0 }.joined(separator: ",")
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

/// Lists of titles, people or keywords; which fields are set depends on the endpoint.
private struct ItemsResponse: Decodable {
    let results: [Item]
    let total_pages: Int?
}

private struct CreditsResponse: Decodable {
    let cast: [Item]
    let crew: [Item]
}

private struct Item: Decodable {
    let id: Int
    let media_type: String?
    let name: String?
    let title: String?
    let vote_count: Int?
    let genre_ids: [Int]?
    let release_date: String?
    let first_air_date: String?
    let profile_path: String?
    let character: String?
    let job: String?

    /// Nil for people and keywords.
    var ref: TitleRef? {
        switch media_type {
        case "tv": TitleRef(id: id, isMovie: false)
        case "movie": TitleRef(id: id, isMovie: true)
        default: nil
        }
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
