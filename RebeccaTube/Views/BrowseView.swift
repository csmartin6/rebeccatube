import SwiftUI

/// Filters at the top, matching titles below.
struct BrowseView: View {
    @State private var model = BrowseModel()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Layout.sectionSpacing) {
                    #if os(tvOS)
                    // Part of the page: a navigation title would stay put and cover posters.
                    Text("rebeccaTube")
                        .font(.title2.bold())
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    #endif
                    FilterBar(model: model)
                    results
                    Text("Data from TMDB and OMDb. This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(Layout.padding)
            }
            #if !os(tvOS)
            .navigationTitle("rebeccaTube")
            #endif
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
            TitleGrid(titles: model.titles)
            if model.isLoading {
                ProgressView().frame(maxWidth: .infinity)
            } else if model.canLoadMore {
                Button("Show more") { model.loadMore() }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

#if os(tvOS)
/// No system effect: `TitleCard` draws its own, clearer highlight.
private struct PosterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}
#endif

/// Posters that open each title's details.
struct TitleGrid: View {
    let titles: [Title]
    /// Apple TV: create every row up front. Needed where the next row can be entirely
    /// off screen, since the remote can't move to a row that doesn't exist yet.
    var loadsAllRows = false
    /// Apple TV: called when a poster in the first row is highlighted.
    var onFirstRowFocused: () -> Void = {}

    #if os(tvOS)
    private static let columnCount = 5

    var body: some View {
        if loadsAllRows {
            VStack(alignment: .leading, spacing: Layout.gridSpacing) {
                ForEach(Array(stride(from: 0, to: titles.count, by: Self.columnCount)), id: \.self) { start in
                    HStack(alignment: .top, spacing: Layout.gridSpacing) {
                        ForEach(titles[start..<min(start + Self.columnCount, titles.count)]) { link(to: $0) }
                        // Keep a short last row's posters the same width.
                        ForEach(titles.count..<max(titles.count, start + Self.columnCount), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                    .focusSection()
                }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Layout.gridSpacing, alignment: .top), count: Self.columnCount),
                      alignment: .leading, spacing: Layout.gridSpacing) {
                ForEach(titles) { link(to: $0) }
            }
        }
    }

    private func link(to title: Title) -> some View {
        NavigationLink(value: title) {
            TitleCard(title: title) {
                if titles.prefix(Self.columnCount).contains(title) { onFirstRowFocused() }
            }
        }
        .buttonStyle(PosterButtonStyle())
    }
    #else
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: Layout.posterWidth), spacing: Layout.gridSpacing, alignment: .top)],
                  alignment: .leading, spacing: Layout.gridSpacing) {
            ForEach(titles) { title in
                NavigationLink(value: title) { TitleCard(title: title) }
                    .buttonStyle(.plain)
            }
        }
    }
    #endif
}

enum Layout {
    #if os(tvOS)
    static let padding: CGFloat = 60
    static let sectionSpacing: CGFloat = 40
    static let gridSpacing: CGFloat = 48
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
