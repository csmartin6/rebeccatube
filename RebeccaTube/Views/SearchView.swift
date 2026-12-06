import SwiftUI

/// Search by name, person, or plain-English request, typed or dictated.
struct SearchView: View {
    @State private var model = SearchModel()
    @State private var scroll = ScrollPosition(edge: .top)

    var body: some View {
        NavigationStack {
            ScrollView {
                results
                    .padding(Layout.padding)
                    .frame(maxWidth: .infinity)
            }
            .scrollPosition($scroll)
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
                TitleGrid(titles: model.titles) {
                    // Keep the keyboard on screen above the first row, or Up can't reach it.
                    withAnimation { scroll.scrollTo(edge: .top) }
                }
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
