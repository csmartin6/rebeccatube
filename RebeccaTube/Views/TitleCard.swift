import SwiftUI

/// Poster with title, length, finish time, services and scores.
struct TitleCard: View {
    let title: Title
    /// Apple TV: called when highlighted, including on return from the detail page.
    var onFocus: () -> Void = {}
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Poster(url: title.poster)
                #if os(tvOS)
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(.white, lineWidth: isFocused ? 6 : 0)
                }
                .shadow(color: .black.opacity(isFocused ? 0.6 : 0), radius: 20, y: 12)
                .scaleEffect(isFocused ? 1.08 : 1)
                .padding(.bottom, 12)
                .animation(.easeOut(duration: 0.15), value: isFocused)
                #endif

            Text(title.name)
                .font(.subheadline.bold())
                .lineLimit(2)
            LengthLine(title: title)
            if let latest = title.latestSeasonText ?? recentReleaseText {
                Text(latest)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ServiceBadges(services: title.services)
            ScoresLine(scores: title.scores)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: isFocused) { if isFocused { onFocus() } }
    }

    /// Full release date for movies from the past year (older ones just show the year).
    private var recentReleaseText: String? {
        guard let date = title.releaseDate, Date().timeIntervalSince(date) < 365 * 86_400 else { return nil }
        return title.releaseText
    }
}

struct Poster: View {
    let url: URL?

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Rectangle().fill(.quaternary)
                .overlay { Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary) }
        }
        .aspectRatio(2 / 3, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// "2h 12m · ends 9:47 PM" — finish time updates every minute.
struct LengthLine: View {
    let title: Title

    var body: some View {
        TimelineView(.everyMinute) { context in
            let parts = [
                title.year,
                title.runtimeText,
                title.finishTime(startingAt: context.date).map {
                    (title.isMovie ? "ends " : "episode ends ") + $0.formatted(date: .omitted, time: .shortened)
                },
            ].compactMap { $0 }
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }
}

struct ServiceBadges: View {
    let services: [StreamingService]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(services) { service in
                Text(service.name)
                    .font(.caption2.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(service.color, in: Capsule())
                    .lineLimit(1)
            }
        }
    }
}

/// "IMDb 8.4 · MC 84 · 🍅 91%", whichever are known.
struct ScoresLine: View {
    let scores: CriticScores?

    var body: some View {
        if let scores, !scores.isEmpty {
            let parts = [
                scores.imdb.map { "IMDb \($0.formatted(.number.precision(.fractionLength(1))))" },
                scores.metacritic.map { "MC \($0)" },
                scores.rottenTomatoes.map { "🍅 \($0)%" },
            ].compactMap { $0 }
            Text(parts.joined(separator: " · "))
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
