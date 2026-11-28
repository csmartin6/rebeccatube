import SwiftUI

/// Details plus a "Watch on …" button for each of our services that has it.
struct TitleDetailView: View {
    let title: Title
    @State private var directLinks: [StreamingService: [URL]] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: Layout.gridSpacing) {
                    Poster(url: title.poster)
                        .frame(width: posterWidth)

                    VStack(alignment: .leading, spacing: 12) {
                        Text(title.name)
                            .font(.title.bold())
                        LengthLine(title: title)
                            .font(.headline)
                        if let seasons = title.seasons, !title.isMovie {
                            Text([seasons == 1 ? "1 season" : "\(seasons) seasons", title.latestSeasonText]
                                .compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                        ScoresLine(scores: title.scores)
                            .font(.headline)

                        ForEach(title.services) { service in
                            WatchButton(service: service, titleName: title.name, directLinks: directLinks[service] ?? [])
                        }
                    }
                }
                Text(title.overview)
                    .font(.body)
            }
            .padding(Layout.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            AsyncImage(url: title.backdrop) { image in
                image.resizable().scaledToFill().opacity(0.15)
            } placeholder: { Color.clear }
            .ignoresSafeArea()
        }
        #if !os(tvOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task { directLinks = await WikidataClient.shared.links(for: title) }
    }

    private var posterWidth: CGFloat {
        #if os(tvOS)
        360
        #else
        130
        #endif
    }
}

/// Opens the title in the service's app when we know its ID there,
/// otherwise the app itself; tries each link until one works.
struct WatchButton: View {
    let service: StreamingService
    let titleName: String
    /// Links straight to this title in the app (from Wikidata), if known.
    let directLinks: [URL]
    @Environment(\.openURL) private var openURL
    @State private var failed = false

    var body: some View {
        Button {
            tryOpen(directLinks + service.candidateURLs)
        } label: {
            Label(directLinks.isEmpty ? "Open \(service.name)" : "Watch on \(service.name)",
                  systemImage: directLinks.isEmpty ? "arrow.up.forward.app" : "play.fill")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tint(service.color)
        #if !os(tvOS)
        .buttonStyle(.borderedProminent)
        #endif
        .alert("Couldn't open \(service.name)", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Make sure the app is installed, then search for “\(titleName)”.")
        }
    }

    private func tryOpen(_ urls: [URL]) {
        guard let url = urls.first else { failed = true; return }
        openURL(url) { accepted in
            if !accepted { tryOpen(Array(urls.dropFirst())) }
        }
    }
}
