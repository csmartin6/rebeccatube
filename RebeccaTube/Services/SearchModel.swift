import Foundation
import Observation
import UIKit

/// Runs searches as the query changes.
@Observable
@MainActor
final class SearchModel {
    enum Phase: Equatable {
        case idle, searching, done
        /// Matching titles exist, but none are on our services.
        case notOnOurServices
        case failed
    }

    var query = ""
    private(set) var titles: [Title] = []
    private(set) var explanation: String?
    private(set) var phase: Phase = .idle

    private let engine = SearchEngine(loader: TitleLoader(tmdb: TMDBClient(token: AppConfig.tmdbReadToken)))

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var suggestions: [String] { SearchIdea.suggestions(for: query) }

    /// Runs from `.task(id:)`, which cancels it when the query changes, so only the
    /// latest search ever updates the results.
    func search() async {
        let text = trimmedQuery
        guard text.count >= 2 else {
            show(.init(), phase: .idle)
            return
        }
        // Wait for a pause in typing or dictation.
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        phase = .searching
        do {
            let outcome = try await engine.search(text) { await Self.corrected($0) }
            guard !Task.isCancelled else { return }
            show(outcome, phase: outcome.titles.isEmpty && outcome.existsElsewhere ? .notOnOurServices : .done)
        } catch {
            guard !Task.isCancelled else { return }
            show(.init(), phase: .failed)
        }
    }

    private func show(_ outcome: SearchEngine.Outcome, phase: Phase) {
        titles = outcome.titles
        explanation = outcome.explanation
        self.phase = phase
    }

    /// The system spell checker's best guess, or nil if every word looks fine.
    private static func corrected(_ text: String) -> String? {
        let checker = UITextChecker()
        var result = text
        var offset = 0
        while offset < (result as NSString).length {
            let all = NSRange(location: 0, length: (result as NSString).length)
            let wrong = checker.rangeOfMisspelledWord(in: result, range: all, startingAt: offset, wrap: false, language: "en_US")
            guard wrong.location != NSNotFound else { break }
            if let guess = checker.guesses(forWordRange: wrong, in: result, language: "en_US")?.first {
                result = (result as NSString).replacingCharacters(in: wrong, with: guess)
                offset = wrong.location + (guess as NSString).length
            } else {
                offset = wrong.location + wrong.length
            }
        }
        return result.lowercased() == text.lowercased() ? nil : result
    }
}
