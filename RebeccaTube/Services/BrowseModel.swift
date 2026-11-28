import Foundation
import Observation

/// Holds the filters and finds matching titles.
///
/// TMDB's discover search handles services and vibe; episode length and critic
/// scores are checked per title, so we page through results until enough match.
@Observable
@MainActor
final class BrowseModel {
    var length: Length = .hour { didSet { filtersChanged() } }
    var vibe: Vibe = .anything { didSet { filtersChanged() } }
    var critics: CriticFilter = .any { didSet { filtersChanged() } }
    var services: Set<StreamingService> = BrowseModel.savedServices() {
        didSet { saveServices(); filtersChanged() }
    }

    private(set) var titles: [Title] = []
    private(set) var isLoading = false
    private(set) var canLoadMore = false
    private(set) var errorMessage: String?

    private let tmdb = TMDBClient(token: AppConfig.tmdbReadToken)
    private var nextPage = 1
    private var totalPages = 1
    private var seen = Set<String>()
    private var generation = 0
    private var loadTask: Task<Void, Never>?

    private static let batchSize = 24
    /// Pages to scan per batch before showing what we have.
    private static let maxPagesPerBatch = 6

    var hasTMDBToken: Bool { !AppConfig.tmdbReadToken.isEmpty }

    func reload() {
        generation += 1
        loadTask?.cancel()
        titles = []
        seen = []
        nextPage = 1
        totalPages = 1
        errorMessage = nil
        loadMore()
    }

    func loadMore() {
        guard !isLoading || titles.isEmpty else { return }
        let generation = generation
        loadTask = Task { await load(generation: generation) }
    }

    private func filtersChanged() {
        if vibe != .anything && !Vibe.available(for: length).contains(vibe) { vibe = .anything; return }
        if !CriticFilter.available(for: length).contains(critics) { critics = .any; return }
        reload()
    }

    private func load(generation: Int) async {
        guard hasTMDBToken else {
            errorMessage = "Add your TMDB token to Config/Secrets.xcconfig."
            return
        }
        guard !services.isEmpty else {
            canLoadMore = false
            return
        }
        isLoading = true
        defer { if generation == self.generation { isLoading = false } }

        let isMovie = length.isMovie
        let chosen = StreamingService.allCases.filter(services.contains)
        let length = length, vibe = vibe, critics = critics
        var found: [Title] = []
        var pagesScanned = 0

        while found.count < Self.batchSize, nextPage <= totalPages, pagesScanned < Self.maxPagesPerBatch {
            guard generation == self.generation, !Task.isCancelled else { return }
            do {
                let page = try await tmdb.discover(isMovie: isMovie, services: chosen, vibe: vibe, page: nextPage)
                totalPages = min(page.totalPages, 500)
                nextPage += 1
                pagesScanned += 1

                let candidates = await details(for: page.ids.filter { !seen.contains("\(isMovie ? "movie" : "tv")-\($0)") }, isMovie: isMovie)
                let matching = await withScores(candidates.filter {
                    !$0.services.isEmpty && (isMovie || length.fits(episodeMinutes: $0.runtime))
                }).filter { critics.passes($0.scores) }

                guard generation == self.generation else { return }
                for title in matching where seen.insert(title.id).inserted {
                    found.append(title)
                    titles.append(title)
                }
            } catch {
                guard generation == self.generation else { return }
                errorMessage = "Couldn't reach TMDB. Check your connection and try again."
                break
            }
        }
        guard generation == self.generation else { return }
        canLoadMore = nextPage <= totalPages
    }

    private nonisolated func details(for ids: [Int], isMovie: Bool) async -> [Title] {
        let tmdb = tmdb
        return await withTaskGroup(of: (Int, Title?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, try? await tmdb.title(id: id, isMovie: isMovie)) }
            }
            var results: [(Int, Title)] = []
            for await (index, title) in group {
                if let title { results.append((index, title)) }
            }
            return results.sorted { $0.0 < $1.0 }.map(\.1) // keep popularity order
        }
    }

    private nonisolated func withScores(_ titles: [Title]) async -> [Title] {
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

    // MARK: - Remember which services are selected

    private static let servicesKey = "selectedServices"

    private static func savedServices() -> Set<StreamingService> {
        let saved = UserDefaults.standard.stringArray(forKey: servicesKey)?.compactMap(StreamingService.init(rawValue:))
        return Set(saved ?? StreamingService.allCases)
    }

    private func saveServices() {
        UserDefaults.standard.set(services.map(\.rawValue), forKey: Self.servicesKey)
    }
}
