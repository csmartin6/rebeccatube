import Foundation

/// Answers a typed or spoken search: a title, a person, or a plain-English request.
struct SearchEngine: Sendable {
    struct Outcome: Sendable {
        var titles: [Title] = []
        /// What the results are, e.g. "Comedy · Movies · 1990s" or "With Tom Hanks".
        var explanation: String?
        /// TMDB had matches, but none on our services.
        var existsElsewhere = false
    }

    let loader: TitleLoader
    private var tmdb: TMDBClient { loader.tmdb }

    private static let wanted = 24
    /// Titles with fewer votes are too obscure to outrank a plain-English reading.
    private static let knownTitleVotes = 20

    /// `correct` fixes spelling, returning nil if there's nothing to fix.
    func search(_ text: String, correct: @Sendable (String) async -> String?) async throws -> Outcome {
        let first = try await find(text)
        guard first.titles.isEmpty, !first.existsElsewhere else { return first }

        // Nothing at all: probably a typo. Try the spell checker, then similar titles.
        if let corrected = await correct(text) {
            var retry = try await find(corrected)
            if !retry.titles.isEmpty {
                retry.explanation = "Showing results for “\(corrected)”" + (retry.explanation.map { " · \($0)" } ?? "")
                return retry
            }
        }
        let similar = try await similarlySpelled(text)
        guard let best = similar.first else { return first }
        let titles = await finish(similar.map(\.ref), services: [])
        return Outcome(titles: titles, explanation: titles.isEmpty ? nil : "Showing results for “\(best.name)”", existsElsewhere: titles.isEmpty)
    }

    private func find(_ text: String) async throws -> Outcome {
        let idea = SearchIdea(text)
        if let reference = idea.similarTo { return try await titlesLike(reference, idea: idea) }

        let named = try await tmdb.search(text)
        let key = SearchIdea.normalized(text)
        let exact = named.filter { SearchIdea.normalized($0.name) == key && $0.votes >= Self.knownTitleVotes }

        // "Modern Family" has "family" in it, but it's a title, not a request.
        if exact.isEmpty || (idea.hasFilters && idea.leftover.isEmpty) {
            if idea.leftover.isEmpty {
                if idea.hasFilters { return await outcome(exact: exact, for: idea, keywords: nil, explanation: idea.summary) }
            } else if let person = try await tmdb.person(named: idea.leftover) {
                let refs = try await tmdb.credits(of: person.id, matching: idea)
                let titles = await finish(refs, idea: idea)
                return Outcome(titles: titles, explanation: ["With \(person.name)", idea.summary].filter { !$0.isEmpty }.joined(separator: " · "),
                               existsElsewhere: titles.isEmpty && !refs.isEmpty)
            } else if let keyword = try await tmdb.keyword(matching: idea.leftover) {
                let topic = keyword.name.prefix(1).uppercased() + keyword.name.dropFirst()
                let summary = [topic, idea.summary].filter { !$0.isEmpty }.joined(separator: " · ")
                if idea.hasFilters { return await outcome(exact: [], for: idea, keywords: keyword.ids, explanation: summary) }
                // A bare topic ("vampires"): titles with that name, then titles about it.
                let byName = await finish(named.map(\.ref), services: [])
                let about = await discover(idea, keywords: keyword.ids)
                return Outcome(titles: Self.merged(byName, about), explanation: nil, existsElsewhere: !named.isEmpty)
            }
        }
        let titles = await finish(named.map(\.ref), services: [])
        return Outcome(titles: titles, existsElsewhere: titles.isEmpty && !named.isEmpty)
    }

    private func outcome(exact: [NamedTitle], for idea: SearchIdea, keywords: String?, explanation: String) async -> Outcome {
        async let exactTitles = finish(exact.map(\.ref), services: [])
        async let found = discover(idea, keywords: keywords)
        return await Outcome(titles: Self.merged(exactTitles, found), explanation: explanation)
    }

    private func titlesLike(_ reference: String, idea: SearchIdea) async throws -> Outcome {
        let matches = try await tmdb.search(reference)
        let key = SearchIdea.normalized(reference)
        var match = matches.first { SearchIdea.normalized($0.name) == key && $0.votes >= Self.knownTitleVotes } ?? matches.first
        if match == nil { match = try await similarlySpelled(reference).first }
        guard let match else { return Outcome() }
        let refs = try await tmdb.recommendations(for: match.ref)
        let titles = await finish(refs, idea: idea)
        return Outcome(titles: titles, explanation: "Similar to \(match.name)", existsElsewhere: titles.isEmpty)
    }

    /// Titles on our services for a request, paging until there are enough.
    private func discover(_ idea: SearchIdea, keywords: String?) async -> [Title] {
        var found: [Title] = []
        for page in 1...4 where found.count < Self.wanted && !Task.isCancelled {
            var perKind: [[Title]] = []
            for isMovie in idea.searchesMovies {
                guard let refs = try? await tmdb.discover(idea, isMovie: isMovie, extraKeywords: keywords, page: page), !refs.isEmpty else { continue }
                perKind.append(await finish(refs, idea: idea))
            }
            if perKind.isEmpty { break }
            found = Self.merged(found, BrowseModel.interleave(perKind))
        }
        return idea.newest ? BrowseModel.newestFirst(found) : found
    }

    /// Loads details and scores, keeping titles that fit the request and are on our services.
    private func finish(_ refs: [TitleRef], idea: SearchIdea) async -> [Title] {
        let length = idea.length
        let kinds = idea.searchesMovies
        let titles = await loader.details(for: refs.filter { kinds.contains($0.isMovie) }).filter {
            $0.isOn(idea.services) && ($0.isMovie || length.fits(episodeMinutes: $0.runtime))
        }
        return await loader.withScores(titles).filter { idea.critics.passes($0.scores) }
    }

    private func finish(_ refs: [TitleRef], services: [StreamingService]) async -> [Title] {
        await loader.withScores(await loader.details(for: refs).filter { $0.isOn(services) })
    }

    /// "braking bad" → Breaking Bad: look up each word, keep titles spelled almost the same.
    private func similarlySpelled(_ text: String) async throws -> [NamedTitle] {
        let key = SearchIdea.normalized(text)
        guard key.count >= 4 else { return [] }
        let allowed = max(1, key.count / 5)
        var matches: [NamedTitle] = []
        for word in Set(key.split(separator: " ").map(String.init)).sorted(by: { $0.count > $1.count }).prefix(3) where word.count >= 3 {
            for title in try await tmdb.search(word) where title.votes >= Self.knownTitleVotes
                && !matches.contains(where: { $0.ref == title.ref })
                && SearchIdea.editDistance(SearchIdea.normalized(title.name), key) <= allowed {
                matches.append(title)
            }
        }
        return matches.sorted { $0.votes > $1.votes }
    }

    private static func merged(_ a: [Title], _ b: [Title]) -> [Title] {
        var seen = Set<String>()
        return (a + b).filter { seen.insert($0.id).inserted }
    }
}

private extension Title {
    /// On one of the given services, or on any of ours if none are given.
    func isOn(_ wanted: [StreamingService]) -> Bool {
        wanted.isEmpty ? !services.isEmpty : services.contains(where: wanted.contains)
    }
}

extension SearchIdea {
    var length: Length {
        switch kind {
        case .halfHour: .halfHour
        case .hour: .hour
        case .movies: .movie
        case .shows, nil: .any
        }
    }

    /// Kinds to search: false = shows, true = movies.
    var searchesMovies: [Bool] {
        switch kind {
        case .movies: [true]
        case .shows, .halfHour, .hour: [false]
        case nil: [false, true]
        }
    }
}
