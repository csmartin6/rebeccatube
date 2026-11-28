import SwiftUI

/// Poster with title, length, finish time, services and scores.
struct TitleCard: View {
    let title: Title

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Poster(url: title.poster)

            Text(title.name)
                .font(.subheadline.bold())
                .lineLimit(2)
            LengthLine(title: title)
            ServiceBadges(services: title.services)
            ScoresLine(scores: title.scores)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

/// "RT 94% · MC 84 · IMDb 8.4".
struct ScoresLine: View {
    let scores: CriticScores?

    var body: some View {
        if let scores, !scores.isEmpty {
            let parts = [
                scores.rottenTomatoes.map { "🍅 \($0)%" },
                scores.metacritic.map { "MC \($0)" },
                scores.imdb.map { "IMDb \($0.formatted(.number.precision(.fractionLength(1))))" },
            ].compactMap { $0 }
            Text(parts.joined(separator: " · "))
                .font(.caption.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}
