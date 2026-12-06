import SwiftUI
import UIKit

@main
struct RebeccaTubeApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Browse", systemImage: "popcorn") { BrowseView() }
                Tab("Search", systemImage: "magnifyingglass", role: .search) { SearchView() }
            }
                #if DEBUG
                .task { await LinkTest.runIfRequested() }
                #endif
        }
    }
}

#if DEBUG
/// Debug aid: launch with `-linkTest <url>` to try opening a link as a universal
/// link only (the way Watch buttons do) and print whether an app accepted it.
enum LinkTest {
    @MainActor
    static func runIfRequested() async {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-linkTest"), index + 1 < args.count,
              let url = URL(string: args[index + 1]) else { return }
        try? await Task.sleep(for: .seconds(2))
        let isWeb = url.scheme == "https"
        let ok = await UIApplication.shared.open(url, options: isWeb ? [.universalLinksOnly: true] : [:])
        // stderr is unbuffered, so the result arrives even if the app is suspended right after.
        fputs("LINKTEST \(url.absoluteString) -> \(ok ? "OPENED" : "REFUSED")\n", stderr)
    }
}
#endif
