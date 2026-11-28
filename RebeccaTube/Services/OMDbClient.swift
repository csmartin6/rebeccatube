import Foundation

/// OMDb (omdbapi.com): Rotten Tomatoes, Metacritic and IMDb scores by IMDb ID.
/// Results are cached on device for two weeks — scores change slowly and the
/// free key allows 1,000 lookups a day.
actor OMDbClient {
    static let shared = OMDbClient()

    private struct Cached: Codable {
        let scores: CriticScores
        let fetched: Date
    }

    private static let defaultsKey = "omdbScores.v1"
    private static let maxAge: TimeInterval = 14 * 86_400
    private var cache: [String: Cached]

    init() {
        let stored = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode([String: Cached].self, from: $0) } ?? [:]
        cache = stored.filter { Date().timeIntervalSince($0.value.fetched) < Self.maxAge }
    }

    func scores(imdbID: String) async -> CriticScores? {
        if let cached = cache[imdbID] { return cached.scores }
        let key = AppConfig.omdbAPIKey
        guard !key.isEmpty else { return nil }

        var components = URLComponents(string: "https://www.omdbapi.com/")!
        components.queryItems = [URLQueryItem(name: "apikey", value: key), URLQueryItem(name: "i", value: imdbID)]
        guard let (data, _) = try? await URLSession.shared.data(from: components.url!),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              response.Response == "True"
        else { return nil }

        cache[imdbID] = Cached(scores: response.scores, fetched: Date())
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
        return response.scores
    }

    private struct Response: Decodable {
        let Response: String
        let Ratings: [Rating]?
        let Metascore: String?
        let imdbRating: String?

        struct Rating: Decodable {
            let Source: String
            let Value: String
        }

        var scores: CriticScores {
            let rt = Ratings?.first { $0.Source == "Rotten Tomatoes" }?.Value
                .replacingOccurrences(of: "%", with: "")
            return CriticScores(
                rottenTomatoes: rt.flatMap { Int($0) },
                metacritic: Metascore.flatMap { Int($0) },   // "N/A" → nil
                imdb: imdbRating.flatMap { Double($0) }
            )
        }
    }
}
