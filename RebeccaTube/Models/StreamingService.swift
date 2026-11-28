import SwiftUI

/// The streaming services we have accounts with, and how to open each app.
///
/// Apps don't publish their URL schemes, so each lists known schemes, tried in order.
/// After that, iPhone/iPad fall back to the website (which opens the app via
/// universal links when installed) and Apple TV to the app's App Store page.
enum StreamingService: String, CaseIterable, Identifiable, Codable, Sendable {
    case hboMax, netflix, hulu, disneyPlus, peacock, paramountPlus, starz, mgmPlus

    var id: String { rawValue }

    var name: String {
        switch self {
        case .hboMax: "HBO Max"
        case .netflix: "Netflix"
        case .hulu: "Hulu"
        case .disneyPlus: "Disney+"
        case .peacock: "Peacock"
        case .paramountPlus: "Paramount+"
        case .starz: "Starz"
        case .mgmPlus: "MGM+"
        }
    }

    /// TMDB "watch provider" IDs (US) for the standalone apps, including ad/premium tiers.
    var tmdbProviderIDs: [Int] {
        switch self {
        case .hboMax: [1899]
        case .netflix: [8, 1796]
        case .hulu: [15]
        case .disneyPlus: [337]
        case .peacock: [386, 387]
        case .paramountPlus: [2303, 2616]
        case .starz: [43]
        case .mgmPlus: [34]
        }
    }

    static func service(forProviderID id: Int) -> StreamingService? {
        allCases.first { $0.tmdbProviderIDs.contains(id) }
    }

    var color: Color {
        switch self {
        case .hboMax: Color(red: 0.36, green: 0.20, blue: 0.85)
        case .netflix: Color(red: 0.90, green: 0.04, blue: 0.08)
        case .hulu: Color(red: 0.11, green: 0.80, blue: 0.47)
        case .disneyPlus: Color(red: 0.07, green: 0.24, blue: 0.62)
        case .peacock: Color(red: 0.95, green: 0.65, blue: 0.10)
        case .paramountPlus: Color(red: 0.00, green: 0.39, blue: 1.00)
        case .starz: Color(red: 0.15, green: 0.15, blue: 0.15)
        case .mgmPlus: Color(red: 0.72, green: 0.58, blue: 0.27)
        }
    }

    private var urlSchemes: [String] {
        switch self {
        case .hboMax: ["hbomax://", "max://"]
        case .netflix: ["nflx://"]
        case .hulu: ["hulu://"]
        case .disneyPlus: ["disneyplus://"]
        case .peacock: ["peacock://", "peacocktv://"]
        case .paramountPlus: ["pplus://", "paramountplus://"]
        case .starz: ["starz://"]
        case .mgmPlus: ["mgmplus://", "epix://"]
        }
    }

    private var website: String {
        switch self {
        case .hboMax: "https://play.hbomax.com"
        case .netflix: "https://www.netflix.com"
        case .hulu: "https://www.hulu.com"
        case .disneyPlus: "https://www.disneyplus.com"
        case .peacock: "https://www.peacocktv.com"
        case .paramountPlus: "https://www.paramountplus.com"
        case .starz: "https://www.starz.com"
        case .mgmPlus: "https://www.mgmplus.com"
        }
    }

    private var appStoreID: Int {
        switch self {
        case .hboMax: 1666653815
        case .netflix: 363590051
        case .hulu: 376510438
        case .disneyPlus: 1446075923
        case .peacock: 1508186374
        case .paramountPlus: 530168168
        case .starz: 550221096
        case .mgmPlus: 1387514950
        }
    }

    /// A web address the app claims as a universal link (per the service's
    /// apple-app-site-association file), so opening it launches the app.
    private var universalHome: String? {
        switch self {
        case .hboMax: "https://play.hbomax.com/"
        case .netflix: "https://www.netflix.com/browse"
        case .hulu: "https://www.hulu.com/open/"
        case .disneyPlus: "https://www.disneyplus.com/"
        case .peacock: "https://www.peacocktv.com/watch/home"
        case .paramountPlus: "https://www.paramountplus.com/"
        case .starz, .mgmPlus: nil
        }
    }

    /// Ways to open the app itself, tried in order: its universal link, then URL schemes.
    var appLinks: [URL] {
        ([universalHome].compactMap { $0 } + urlSchemes).compactMap(URL.init(string:))
    }

    /// Last resort when the app won't open: its App Store page on Apple TV,
    /// the website on iPhone/iPad.
    var fallbackURL: URL {
        #if os(tvOS)
        URL(string: "https://apps.apple.com/us/app/id\(appStoreID)")!
        #else
        URL(string: website)!
        #endif
    }
}
