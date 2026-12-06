import SwiftUI

/// Search by name across all our services.
struct SearchView: View {
    @State private var model = SearchModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                results
                    .padding(Layout.padding)
                    .frame(maxWidth: .infinity)
            }
            #if !os(tvOS)
            .navigationTitle("Search")
            #endif
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
            .searchable(text: $model.query, prompt: "Shows and movies")
            .autocorrectionDisabled()
        }
        .task(id: model.trimmedQuery) { await model.search() }
    }

    @ViewBuilder
    private var results: some View {
        if !model.titles.isEmpty {
            // Keep the last results up while a longer query loads.
            TitleGrid(titles: model.titles)
                .opacity(model.phase == .searching ? 0.5 : 1)
        } else {
            switch model.phase {
            case .idle:
                ContentUnavailableView("Find something to watch", systemImage: "magnifyingglass",
                                       description: Text("Type the name of a show or movie."))
            case .searching:
                ProgressView()
            case .done:
                ContentUnavailableView.search(text: model.trimmedQuery)
            case .notOnOurServices:
                ContentUnavailableView("Not on our services", systemImage: "tv.slash",
                                       description: Text("“\(model.trimmedQuery)” exists, but none of our services are streaming it right now."))
            case .failed:
                ContentUnavailableView("Something went wrong", systemImage: "wifi.exclamationmark",
                                       description: Text("Couldn't reach TMDB. Check your connection and try again."))
            }
        }
    }
}
