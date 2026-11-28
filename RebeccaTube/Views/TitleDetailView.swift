import SwiftUI

/// Details plus a "Watch on …" button for each of our services that has it.
struct TitleDetailView: View {
    let title: Title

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
                            Text(seasons == 1 ? "1 season" : "\(seasons) seasons")
                                .foregroundStyle(.secondary)
                        }
                        ScoresLine(scores: title.scores)
                            .font(.headline)

                        ForEach(title.services) { service in
                            WatchButton(service: service, titleName: title.name)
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
    }

    private var posterWidth: CGFloat {
        #if os(tvOS)
        360
        #else
        130
        #endif
    }
}

/// Opens the service's app, trying each known link until one works.
struct WatchButton: View {
    let service: StreamingService
    let titleName: String
    @Environment(\.openURL) private var openURL
    @State private var failed = false

    var body: some View {
        Button {
            tryOpen(service.candidateURLs)
        } label: {
            Label("Watch on \(service.name)", systemImage: "play.fill")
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
