import Foundation

/// API keys, injected at build time from Config/Secrets.xcconfig (gitignored)
/// through Config/Info.plist.
enum AppConfig {
    static var tmdbReadToken: String { value("TMDBReadToken") }
    static var omdbAPIKey: String { value("OMDbAPIKey") }

    private static func value(_ key: String) -> String {
        let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        // An unset build setting leaves "$(NAME)" or "".
        return raw.hasPrefix("$(") ? "" : raw.trimmingCharacters(in: .whitespaces)
    }
}
