import SwiftUI
import UIKit

/// Search by name, person, or plain-English request, typed or dictated.
struct SearchView: View {
    @State private var model = SearchModel()
    @State private var page = SearchPage()

    var body: some View {
        NavigationStack {
            ScrollView {
                results
                    .padding(Layout.padding)
                    .frame(maxWidth: .infinity)
                    #if os(tvOS)
                    .background { ScrollViewFinder(page: page) }
                    #endif
            }
            #if !os(tvOS)
            .navigationTitle("Search")
            #endif
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
        }
        // The system search field accepts dictation: the remote's Siri button on
        // Apple TV, the keyboard's microphone on iPhone and iPad.
        .searchable(text: $model.query, prompt: "Title, actor, or “funny 90s movies”")
        .searchSuggestions { suggestions }
        .autocorrectionDisabled()
        .task(id: model.trimmedQuery) { await model.search() }
    }

    @ViewBuilder
    private var suggestions: some View {
        #if os(tvOS)
        ForEach(model.suggestions, id: \.self) { Text($0).searchCompletion($0) }
        #else
        // On iPhone and iPad suggestions cover the results, so only offer them up front.
        if model.trimmedQuery.isEmpty {
            ForEach(model.suggestions, id: \.self) { Text($0).searchCompletion($0) }
        }
        #endif
    }

    @ViewBuilder
    private var results: some View {
        if !model.titles.isEmpty {
            VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                if let explanation = model.explanation {
                    Label(explanation, systemImage: "sparkle.magnifyingglass")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                TitleGrid(titles: model.titles, loadsAllRows: true) { page.showKeyboard() }
            }
            // Keep the last results up while the next search loads.
            .opacity(model.phase == .searching ? 0.5 : 1)
        } else {
            switch model.phase {
            case .idle:
                ContentUnavailableView("Find something to watch", systemImage: "mic", description: Text(Self.hint))
            case .searching:
                ProgressView()
            case .done:
                ContentUnavailableView.search(text: model.trimmedQuery)
            case .notOnOurServices:
                ContentUnavailableView("Not on our services", systemImage: "tv.slash",
                                       description: Text("None of our services are streaming a match for “\(model.trimmedQuery)” right now."))
            case .failed:
                ContentUnavailableView("Something went wrong", systemImage: "wifi.exclamationmark",
                                       description: Text("Couldn't reach TMDB. Check your connection and try again."))
            }
        }
    }

    #if os(tvOS)
    private static let hint = "Type, or hold the Siri button on the remote and say something like “scary movies from the eighties” or “shows like The Bear”."
    #else
    private static let hint = "Type, or tap the microphone and say something like “scary movies from the eighties” or “shows like The Bear”."
    #endif
}

/// Keeps the Apple TV keyboard on screen above the first row of results. Once it's
/// scrolled away, Up can't reach it and the highlight is lost. SwiftUI's own scrolling
/// can't do this: the keyboard sits above what it considers the top of the page.
@MainActor
final class SearchPage {
    weak var scrollView: UIScrollView?

    func showKeyboard() {
        guard let scrollView else { return }
        Task {
            // Let the system finish scrolling to the highlighted poster, or it wins.
            try? await Task.sleep(for: .milliseconds(350))
            scrollView.setContentOffset(CGPoint(x: 0, y: -scrollView.adjustedContentInset.top), animated: true)
        }
    }
}

#if os(tvOS)
/// Finds the scroll view this is placed in.
private struct ScrollViewFinder: UIViewRepresentable {
    let page: SearchPage

    final class Probe: UIView {
        var page: SearchPage?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var view = superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            if let found = view as? UIScrollView { page?.scrollView = found }
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.page = page
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) {}
}
#endif
