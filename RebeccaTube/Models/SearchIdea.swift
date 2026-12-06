import Foundation

/// A typed or spoken request, understood: "funny 90s movies on Hulu" →
/// comedy, 1990–1999, movies, Hulu.
///
/// Rule-based on purpose: Apple's language models (FoundationModels) aren't
/// available on tvOS, and this is instant and works offline.
struct SearchIdea: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case shows, halfHour, hour, movies }

    /// A genre or mood, as TMDB genres or (where TMDB has none) a keyword.
    struct Theme: Equatable, Sendable {
        let name: String
        var movieGenres = ""
        var tvGenres = ""
        var movieKeywords = ""
        var tvKeywords = ""
    }

    var kind: Kind?
    var themes: [Theme] = []
    var years: ClosedRange<Int>?
    var services: [StreamingService] = []
    var critics: CriticFilter = .any
    var newest = false
    /// "shows like …": the title to find similar ones to.
    var similarTo: String?
    /// Words that weren't understood: perhaps an actor, a topic, or part of a title.
    var leftover = ""

    var hasFilters: Bool {
        kind != nil || !themes.isEmpty || years != nil || !services.isEmpty || critics != .any || newest
    }

    /// "Comedy · Movies · 1990s · Hulu", so you can see what was understood.
    var summary: String {
        var parts = themes.map(\.name)
        switch kind {
        case .shows: parts.append("Shows")
        case .halfHour: parts.append("~½ hour shows")
        case .hour: parts.append("~1 hour shows")
        case .movies: parts.append("Movies")
        case nil: break
        }
        if let years {
            if years.count == 1 { parts.append(String(years.lowerBound)) }
            else if years.lowerBound < 1930 { parts.append("Before \(years.upperBound + 1)") }
            else { parts.append("\(years.lowerBound)s") }
        }
        parts += services.map(\.name)
        if critics != .any { parts.append(critics.rawValue) }
        if newest { parts.append("Newest") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Parsing

    init() {}

    init(_ text: String, currentYear: Int = Calendar.current.component(.year, from: Date())) {
        var words = Self.words(in: text)

        // "shows like The Bear", "something similar to Succession"
        for marker in [["similar", "to"], ["like"]] {
            if let index = words.firstRange(of: marker), index.upperBound < words.count,
               Self.isOnlyLeadIn(words[..<index.lowerBound]) {
                similarTo = words[index.upperBound...].joined(separator: " ")
                words = Array(words[..<index.lowerBound])
            }
        }

        var rest: [String] = []
        var index = 0
        while index < words.count {
            // Longest phrase first, so "true crime" wins over "crime".
            let match = (1...min(Self.longestPhrase, words.count - index)).reversed().lazy
                .compactMap { length -> (Int, Meaning)? in
                    Self.meaning(of: words[index..<(index + length)].joined(separator: " ")).map { (length, $0) }
                }.first
            if let (length, meaning) = match {
                apply(meaning, currentYear: currentYear)
                index += length
            } else if let range = Self.years(words[index], currentYear: currentYear) {
                years = range
                index += 1
            } else {
                rest.append(words[index])
                index += 1
            }
        }
        // Small words only matter inside names ("lord of the rings"), not at the edges.
        while let first = rest.first, Self.smallWords.contains(first) { rest.removeFirst() }
        while let last = rest.last, Self.smallWords.contains(last) { rest.removeLast() }
        leftover = rest.joined(separator: " ")
    }

    private enum Meaning {
        case themes([Theme]), kind(Kind), service(StreamingService), critics(CriticFilter)
        case newest, years(ClosedRange<Int>), thisYear(offset: Int), ignore
    }

    private mutating func apply(_ meaning: Meaning, currentYear: Int) {
        switch meaning {
        case .themes(let new): for theme in new where !themes.contains(theme) { themes.append(theme) }
        case .kind(let new):
            // "half hour shows": keep the more specific one.
            if kind == nil || new != .shows { kind = new }
        case .service(let service): if !services.contains(service) { services.append(service) }
        case .critics(let filter): critics = filter
        case .newest: newest = true
        case .years(let range): years = range
        case .thisYear(let offset): years = (currentYear + offset)...(currentYear + offset)
        case .ignore: break
        }
    }

    /// Lowercase words without punctuation; "sci-fi" → "sci fi", "disney+" → "disney plus".
    static func words(in text: String) -> [String] {
        text.lowercased()
            .folding(options: .diacriticInsensitive, locale: nil)
            .replacingOccurrences(of: "+", with: " plus ")
            .replacingOccurrences(of: "&", with: " and ")
            .replacingOccurrences(of: "['’‘]", with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// For comparing titles: no case, punctuation or leading article.
    static func normalized(_ title: String) -> String {
        var words = words(in: title)
        if words.count > 1, ["the", "a", "an"].contains(words[0]) { words.removeFirst() }
        return words.joined(separator: " ")
    }

    private static func isOnlyLeadIn(_ words: ArraySlice<String>) -> Bool {
        let allowed: Set<String> = smallWords.union(["show", "shows", "movie", "movies", "series", "film", "films",
                                                     "something", "anything", "more", "find", "me", "watch", "want", "i", "to", "stuff", "things"])
        return !words.isEmpty && words.allSatisfy(allowed.contains)
    }

    /// "90s", "1990s", "1994".
    private static func years(_ word: String, currentYear: Int) -> ClosedRange<Int>? {
        if word.hasSuffix("s"), let number = Int(word.dropLast()), number % 10 == 0 {
            if (1920...currentYear).contains(number) { return number...(number + 9) }
            if (20...90).contains(number), word.count == 3 { return (1900 + number)...(1909 + number) }
        }
        if word.count == 4, let year = Int(word), (1920...currentYear).contains(year) { return year...year }
        return nil
    }

    private static func meaning(of phrase: String) -> Meaning? {
        if let exact = vocabulary[phrase] { return exact }
        // Forgive a typo in a longer genre word: "comdy", "documentry".
        guard phrase.count >= 5, !phrase.contains(" ") else { return nil }
        return typoTargets.first { abs($0.count - phrase.count) <= 1 && editDistance($0, phrase) == 1 }.flatMap { vocabulary[$0] }
    }

    /// Letters inserted, deleted, changed or swapped to turn one string into the other.
    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { table[i][0] = i }
        for j in 0...b.count { table[0][j] = j }
        guard !a.isEmpty, !b.isEmpty else { return max(a.count, b.count) }
        for i in 1...a.count {
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                table[i][j] = min(table[i - 1][j] + 1, table[i][j - 1] + 1, table[i - 1][j - 1] + cost)
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] {
                    table[i][j] = min(table[i][j], table[i - 2][j - 2] + 1)
                }
            }
        }
        return table[a.count][b.count]
    }

    // MARK: - Vocabulary

    private static let comedy = Theme(name: "Comedy", movieGenres: "35", tvGenres: "35")
    private static let drama = Theme(name: "Drama", movieGenres: "18", tvGenres: "18")
    private static let crime = Theme(name: "Crime", movieGenres: "80", tvGenres: "80")
    private static let romance = Theme(name: "Romance", movieGenres: "10749", tvKeywords: "9840")
    private static let documentary = Theme(name: "Documentary", movieGenres: "99", tvGenres: "99")
    private static let trueCrime = Theme(name: "True Crime", movieKeywords: "33722", tvKeywords: "33722")
    private static let period = Theme(name: "Period", movieKeywords: "15060|195013|12995|15126", tvKeywords: "15060|195013|12995|15126")

    private static let themeWords: [(Theme, [String])] = [
        (comedy, ["comedy", "comedies", "funny", "hilarious", "sitcom", "sitcoms"]),
        (drama, ["drama", "dramas", "dramatic"]),
        (crime, ["crime", "gangster", "gangsters", "mafia", "cop"]),
        (trueCrime, ["true crime"]),
        (Theme(name: "Mystery", movieGenres: "9648", tvGenres: "9648"), ["mystery", "mysteries", "whodunit", "whodunits", "detective", "detectives"]),
        (period, ["period", "period drama", "period dramas", "period piece", "period pieces", "costume drama", "costume dramas", "historical"]),
        (Theme(name: "Sci-Fi", movieGenres: "878", tvGenres: "10765"), ["sci fi", "scifi", "science fiction"]),
        (Theme(name: "Fantasy", movieGenres: "14", tvGenres: "10765"), ["fantasy"]),
        (Theme(name: "Feel-Good", movieKeywords: "383896|275276", tvKeywords: "383896|275276"), ["feel good", "feelgood", "uplifting", "heartwarming", "wholesome", "cozy", "cosy", "comforting"]),
        (Theme(name: "Action", movieGenres: "28|12", tvGenres: "10759"), ["action", "adventure", "action adventure"]),
        (documentary, ["documentary", "documentaries", "doc", "docs", "docuseries"]),
        (Theme(name: "Animation", movieGenres: "16", tvGenres: "16"), ["animation", "animated", "cartoon", "cartoons"]),
        (Theme(name: "Anime", movieKeywords: "210024", tvKeywords: "210024"), ["anime"]),
        (Theme(name: "Reality", tvGenres: "10764"), ["reality", "reality tv", "reality show", "reality shows"]),
        (Theme(name: "Horror", movieGenres: "27", tvKeywords: "315058"), ["horror", "scary", "spooky", "creepy", "terrifying"]),
        (Theme(name: "Thriller", movieGenres: "53", tvKeywords: "316362|288394"), ["thriller", "thrillers", "suspense", "suspenseful", "tense"]),
        (romance, ["romance", "romances", "romantic", "love story", "love stories"]),
        (Theme(name: "Family", movieGenres: "10751", tvGenres: "10751|10762"), ["family", "kids", "family friendly", "for kids", "for the kids", "for the family", "childrens"]),
        (Theme(name: "War", movieGenres: "10752", tvGenres: "10768"), ["war"]),
        (Theme(name: "Western", movieGenres: "37", tvGenres: "37"), ["western", "westerns", "cowboy", "cowboys"]),
        (Theme(name: "Musical", movieGenres: "10402", tvKeywords: "4344"), ["musical", "musicals"]),
    ]

    private static let vocabulary: [String: Meaning] = {
        var all: [String: Meaning] = [:]
        for (theme, words) in themeWords { for word in words { all[word] = .themes([theme]) } }
        func add(_ meaning: Meaning, _ phrases: String...) { for phrase in phrases { all[phrase] = meaning } }
        add(.themes([romance, comedy]), "romcom", "romcoms", "rom com", "rom coms", "romantic comedy", "romantic comedies")

        add(.kind(.movies), "movie", "movies", "film", "films", "flick", "flicks")
        add(.kind(.shows), "show", "shows", "series", "tv", "tv show", "tv shows", "tv series", "television")
        add(.kind(.halfHour), "half hour", "half an hour", "half hour long", "30 minute", "30 minutes", "thirty minute", "thirty minutes", "30 min")
        add(.kind(.hour), "hour long", "one hour", "1 hour", "an hour", "60 minute", "60 minutes", "sixty minute")

        // Bare "max" is left out: "Mad Max" is likelier than the service.
        add(.service(.hboMax), "hbo", "hbo max", "on max")
        add(.service(.netflix), "netflix")
        add(.service(.hulu), "hulu")
        add(.service(.disneyPlus), "disney", "disney plus")
        add(.service(.peacock), "peacock")
        add(.service(.paramountPlus), "paramount", "paramount plus")
        add(.service(.starz), "starz", "stars network")
        add(.service(.mgmPlus), "mgm", "mgm plus")

        add(.critics(.imdb75), "good", "great", "well reviewed", "highly rated", "top rated", "acclaimed", "critically acclaimed", "award winning")
        add(.critics(.imdb8), "best", "the best", "best rated", "amazing", "excellent")
        add(.newest, "new", "newest", "latest", "recent", "just released")

        for (word, decade) in [("twenties", 1920), ("thirties", 1930), ("forties", 1940), ("fifties", 1950), ("sixties", 1960),
                               ("seventies", 1970), ("eighties", 1980), ("nineties", 1990), ("two thousands", 2000), ("twenty tens", 2010)] {
            all[word] = .years(decade...(decade + 9))
        }
        add(.years(1900...1979), "classic", "classics", "old", "old time")
        add(.thisYear(offset: 0), "this year", "from this year")
        add(.thisYear(offset: -1), "last year", "from last year")

        add(.ignore, "show me", "find me", "find", "give me", "i want to watch", "i want", "i want to see", "we want to watch", "lets watch",
            "what are some", "what are", "are there any", "something", "anything", "some", "please", "can you find", "search for",
            "look for", "to watch", "that are", "that is", "thats", "i feel like", "im in the mood for", "in the mood for", "play",
            "really", "very", "set in the", "from the", "in the", "on", "kind of", "a", "an")
        return all
    }()

    private static let longestPhrase = vocabulary.keys.map { $0.split(separator: " ").count }.max() ?? 1
    private static let smallWords: Set<String> = ["the", "a", "an", "of", "in", "on", "from", "with", "about", "and", "or", "to", "for", "by", "starring", "featuring", "that", "is", "are", "at", "any"]
    /// Single genre words long enough that one wrong letter is clearly a typo.
    private static let typoTargets = themeWords.flatMap(\.1).filter { $0.count >= 6 && !$0.contains(" ") }.sorted()

    // MARK: - Suggestions

    private static let examples = [
        "Funny half hour shows", "Scary movies", "Romantic comedies", "Crime shows on HBO Max", "Period dramas", "90s movies",
        "Christmas movies", "Best documentaries", "Feel good movies", "Murder mysteries", "Sci-fi shows", "True crime",
        "New movies", "New shows on Netflix", "Classic movies", "80s comedies", "Family movies on Disney+", "Thrillers on Peacock",
        "Animated movies", "Spy thrillers", "Action movies", "Heist movies", "Shows like The Bear", "Shows like Succession",
        "Movies with Tom Hanks", "Movies with Meryl Streep", "British mysteries", "Historical dramas", "Reality shows",
        "Vampire shows", "War movies", "Westerns", "Musicals", "2000s comedies", "Best movies this year", "Half hour comedies on Hulu",
        "Horror shows", "Fantasy shows", "Hour long dramas", "Kids movies", "Workplace comedies",
    ]

    /// Up to four ready-made searches that fit what's typed so far.
    static func suggestions(for text: String) -> [String] {
        let typed = words(in: text)
        guard !typed.isEmpty else { return Array(examples.prefix(4)) }
        let whole = typed.joined(separator: " ")
        return Array(examples.filter { example in
            let candidate = words(in: example)
            guard candidate.joined(separator: " ") != whole else { return false }
            return typed.allSatisfy { word in candidate.contains { $0.hasPrefix(word) } }
        }.sorted { a, b in
            let pa = words(in: a).joined(separator: " ").hasPrefix(whole), pb = words(in: b).joined(separator: " ").hasPrefix(whole)
            return pa && !pb
        }.prefix(4))
    }
}

private extension Array where Element == String {
    func firstRange(of phrase: [String]) -> Range<Int>? {
        guard count >= phrase.count else { return nil }
        for start in 0...(count - phrase.count) where Array(self[start..<(start + phrase.count)]) == phrase {
            return start..<(start + phrase.count)
        }
        return nil
    }
}
