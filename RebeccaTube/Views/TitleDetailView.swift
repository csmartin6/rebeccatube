import SwiftUI
import UIKit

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
                        if let released = title.releaseText {
                            Text(released)
                                .foregroundStyle(.secondary)
                        }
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
    @State private var failed = false

    var body: some View {
        Button {
            Task { await watch() }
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

    /// Title link → app link → App Store/website.
    ///
    /// Web links are opened as *universal links only*: the system hands them to the
    /// installed app that claims them, or reports failure. (Opened normally, Apple TV
    /// has no browser to fall back to and simply refuses them.)
    private func watch() async {
        for url in directLinks + service.appLinks {
            if await open(url, appOnly: true) { return }
        }
        #if os(tvOS)
        let fallback = service.fallbackURL
        #else
        // On iPhone/iPad, show the title's web page if we have one.
        let fallback = directLinks.first { $0.scheme == "https" } ?? service.fallbackURL
        #endif
        if await open(fallback, appOnly: false) { return }
        failed = true
    }

    private func open(_ url: URL, appOnly: Bool) async -> Bool {
        let isWeb = url.scheme == "https" || url.scheme == "http"
        let options: [UIApplication.OpenExternalURLOptionsKey: Any] = isWeb && appOnly ? [.universalLinksOnly: true] : [:]
        return await UIApplication.shared.open(url, options: options)
    }
}
