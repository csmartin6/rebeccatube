import Foundation

/// Looks up each service's own ID for a title (e.g. Netflix "80057281") in Wikidata,
/// the free, openly licensed database behind Wikipedia, matched by TMDB ID.
/// Used to open the streaming app straight to the title.
actor WikidataClient {
    static let shared = WikidataClient()

    private var cache: [String: [StreamingService: [URL]]] = [:]

    /// Deep links to the title in each service that Wikidata knows about.
    func links(for title: Title) async -> [StreamingService: [URL]] {
        if let cached = cache[title.id] { return cached }
        let tmdbProperty = title.isMovie ? "P4947" : "P4983"
        let query = """
        SELECT ?p ?v WHERE {
          ?item wdt:\(tmdbProperty) "\(title.tmdbID)" .
          VALUES ?p { wdt:P1874 wdt:P6466 wdt:P6467 wdt:P13902 wdt:P7595 wdt:P7596 wdt:P8298 }
          ?item ?p ?v .
        }
        """
        var components = URLComponents(string: "https://query.wikidata.org/sparql")!
        components.queryItems = [URLQueryItem(name: "query", value: query)]
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.setValue("application/sparql-results+json", forHTTPHeaderField: "Accept")
        // Wikimedia asks clients to identify themselves.
        request.setValue("rebeccaTube/1.0 (personal iOS/tvOS app)", forHTTPHeaderField: "User-Agent")

        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let response = try? JSONDecoder().decode(Response.self, from: data)
        else { return [:] }

        var ids: [String: [String]] = [:]
        for binding in response.results.bindings {
            let property = binding.p.value.components(separatedBy: "/").last ?? ""
            ids[property, default: []].append(binding.v.value)
        }
        let links = Self.links(from: ids, isMovie: title.isMovie)
        cache[title.id] = links
        return links
    }

    /// Wikidata property → deep links, most reliable first for each service.
    private static func links(from ids: [String: [String]], isMovie: Bool) -> [StreamingService: [URL]] {
        func urls(_ property: String, _ make: (String) -> String) -> [URL] {
            (ids[property] ?? []).compactMap { URL(string: make($0)) }
        }
        var links: [StreamingService: [URL]] = [:]

        // Netflix: the app's own scheme works on Apple TV; the web link opens the app on iPhone.
        links[.netflix] = urls("P1874") { "nflx://www.netflix.com/title/\($0)" }
            + urls("P1874") { "https://www.netflix.com/title/\($0)" }
        links[.hulu] = isMovie
            ? urls("P6466") { "https://www.hulu.com/movie/\($0)" }
            : urls("P6467") { "https://www.hulu.com/series/\($0)" }
        // Disney+ "browse/entity-…" is the current URL format; older series/movie IDs as backup.
        links[.disneyPlus] = urls("P13902") { "https://www.disneyplus.com/browse/\($0)" }
            + (isMovie ? urls("P7595") { "https://www.disneyplus.com/movies/wd/\($0)" }
                       : urls("P7596") { "https://www.disneyplus.com/series/wp/\($0)" })
        // Newer "show/<uuid>" IDs match today's HBO Max; older "series/urn:hbo:…" ones may redirect.
        links[.hboMax] = urls("P8298") { "https://play.hbomax.com/\($0)" }
            .sorted { $0.absoluteString.contains("/show/") && !$1.absoluteString.contains("/show/") }
        // Peacock's IDs in Wikidata are "stream-tv/…" web pages, which the Peacock app
        // doesn't claim (it only handles /watch/* and /deeplink/*), so they're not used.

        return links.filter { !$0.value.isEmpty }
    }

    private struct Response: Decodable {
        let results: Results
        struct Results: Decodable { let bindings: [Binding] }
        struct Binding: Decodable {
            let p: Value
            let v: Value
        }
        struct Value: Decodable { let value: String }
    }
}
