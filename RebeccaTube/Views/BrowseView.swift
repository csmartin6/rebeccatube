import SwiftUI

/// Filters at the top, matching titles below.
struct BrowseView: View {
    @State private var model = BrowseModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    FilterBar(model: model)
                    results
                    Text("Data from TMDB and OMDb. This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(Layout.padding)
            }
            .navigationTitle("rebeccaTube")
            .navigationDestination(for: Title.self) { TitleDetailView(title: $0) }
        }
        .task { if model.titles.isEmpty { model.reload() } }
    }

    @ViewBuilder
    private var results: some View {
        if let error = model.errorMessage, model.titles.isEmpty {
            ContentUnavailableView("Something went wrong", systemImage: "wifi.exclamationmark", description: Text(error))
        } else if model.services.isEmpty {
            ContentUnavailableView("No services selected", systemImage: "tv", description: Text("Pick at least one streaming service."))
        } else if model.titles.isEmpty && !model.isLoading {
            ContentUnavailableView("Nothing matches", systemImage: "popcorn", description: Text("Try another vibe or loosen the critics filter."))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: Layout.posterWidth), spacing: Layout.gridSpacing, alignment: .top)],
                      alignment: .leading, spacing: Layout.gridSpacing) {
                ForEach(model.titles) { title in
                    NavigationLink(value: title) { TitleCard(title: title) }
                        #if os(tvOS)
                        .buttonStyle(.borderless)
                        #else
                        .buttonStyle(.plain)
                        #endif
                }
            }
            if model.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if model.canLoadMore {
                Button("Show more") { model.loadMore() }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

enum Layout {
    #if os(tvOS)
    static let padding: CGFloat = 60
    static let sectionSpacing: CGFloat = 40
    static let gridSpacing: CGFloat = 48
    static let posterWidth: CGFloat = 240
    #else
    static let padding: CGFloat = 16
    static let sectionSpacing: CGFloat = 20
    static let gridSpacing: CGFloat = 16
    static let posterWidth: CGFloat = 150
    #endif
}

#Preview {
    BrowseView()
}
